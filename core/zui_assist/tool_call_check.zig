const std = @import("std");
const model = @import("model.zig");

const Conversation = model.Conversation;
const Tool = model.Tool;
const ToolCall = model.ToolCall;
const Value = std.json.Value;

/// Schemas nested deeper are refused, so a schema cannot exhaust the stack.
pub const max_schema_depth = 32;

/// Checks a model's tool call before it is answered: its name must be a
/// tool of the conversation, and its arguments JSON that its schema
/// accepts. Both are parsed into the scratch given at `init`, so a check
/// allocates nothing.
///
/// The schema keywords it checks are `type` (`object`, `array`, `string`,
/// `integer`, `number`, `boolean`), `properties`, `required`,
/// `additionalProperties` as a boolean, `items` as one schema, and `enum`
/// of strings; `description` and `title` it reads past. A schema using any
/// other keyword is not understood, and every call of its tool is refused
/// rather than accepted unchecked.
///
/// ```zig
/// var checker: zui_assist.ToolCallChecker = .init(scratch);
/// switch (checker.check(&conversation, call)) {
///     .accepted => |tool| answerTool(tool, call),
///     .refused => |*refusal| answerRefusal(call, refusal.message()),
/// }
/// ```
pub const ToolCallChecker = struct {
    scratch: []u8,

    pub fn init(scratch: []u8) ToolCallChecker {
        return .{ .scratch = scratch };
    }

    pub fn check(self: *ToolCallChecker, conversation: *const Conversation, call: ToolCall) ToolCallVerdict {
        var refusal: ToolCallRefusal = .{ .reason = .unknown_tool };
        var message: std.Io.Writer = .fixed(&refusal.message_buffer);
        const outcome = self.checkWriting(conversation, call, &message);
        refusal.message_len = @intCast(message.end);
        switch (outcome) {
            .accepted => |tool| return .{ .accepted = tool },
            .refused => |reason| {
                refusal.reason = reason;
                return .{ .refused = refusal };
            },
        }
    }

    const Outcome = union(enum) { accepted: *const Tool, refused: ToolCallRefusal.Reason };

    fn checkWriting(self: *ToolCallChecker, conversation: *const Conversation, call: ToolCall, message: *std.Io.Writer) Outcome {
        const tool = conversation.toolNamed(call.name) orelse {
            message.print("refused: there is no tool named {s}; the tools are ", .{call.name}) catch {};
            for (conversation.tools, 0..) |known, index| {
                message.print("{s}{s}", .{ if (index == 0) "" else ", ", known.name }) catch {};
            }
            return .{ .refused = .unknown_tool };
        };
        var fixed_allocator: std.heap.FixedBufferAllocator = .init(self.scratch);
        const allocator = fixed_allocator.allocator();
        const schema = std.json.parseFromSliceLeaky(Value, allocator, tool.parameters, .{}) catch |err| {
            if (err == error.OutOfMemory) return self.tooLarge(message, "the schema of {s} does not", call.name);
            message.print("refused: the schema of {s} is not JSON", .{call.name}) catch {};
            return .{ .refused = .schema_not_supported };
        };
        var validation: Validation = .{ .message = message, .tool_name = call.name };
        validation.checkSchema(schema, 0) catch return .{ .refused = .schema_not_supported };
        const arguments = std.json.parseFromSliceLeaky(Value, allocator, call.arguments, .{}) catch |err| {
            if (err == error.OutOfMemory) return self.tooLarge(message, "the arguments of {s} do not", call.name);
            message.print("refused: the arguments of {s} are not JSON", .{call.name}) catch {};
            return .{ .refused = .arguments_not_json };
        };
        validation.matches(schema, arguments) catch return .{ .refused = .arguments_do_not_match };
        return .{ .accepted = tool };
    }

    fn tooLarge(self: *const ToolCallChecker, message: *std.Io.Writer, comptime what_does_not: []const u8, tool_name: []const u8) Outcome {
        message.print("refused: " ++ what_does_not ++ " fit the {d} bytes zui_assist checks a call in", .{ tool_name, self.scratch.len }) catch {};
        return .{ .refused = .too_large };
    }
};

pub const ToolCallVerdict = union(enum) {
    accepted: *const Tool,
    refused: ToolCallRefusal,
};

/// Why a tool call was refused, and the words the model is given as the
/// tool's result.
pub const ToolCallRefusal = struct {
    reason: Reason,
    message_buffer: [max_message_bytes]u8 = undefined,
    message_len: u16 = 0,

    pub const max_message_bytes = 256;

    pub const Reason = enum {
        unknown_tool,
        arguments_not_json,
        arguments_do_not_match,
        /// The application's schema uses what the checker does not check.
        schema_not_supported,
        /// The schema and the arguments do not fit the checker's scratch.
        too_large,
    };

    /// "refused: the arguments of berth do not match its schema: berth must be an integer",
    /// cut to `max_message_bytes`.
    pub fn message(self: *const ToolCallRefusal) []const u8 {
        return self.message_buffer[0..self.message_len];
    }
};

const Refused = error{Refused};

const Validation = struct {
    message: *std.Io.Writer,
    tool_name: []const u8,
    path_buffer: [128]u8 = undefined,
    path_len: usize = 0,

    const known_keywords = [_][]const u8{ "type", "properties", "required", "additionalProperties", "items", "enum", "description", "title" };
    const known_types = [_][]const u8{ "object", "array", "string", "integer", "number", "boolean" };

    fn checkSchema(self: *Validation, schema: Value, depth: usize) Refused!void {
        if (depth == max_schema_depth) return self.schemaProblem("nests deeper than {d}", .{max_schema_depth});
        if (schema != .object) return self.schemaProblem("has a schema that is not an object", .{});
        var keywords = schema.object.iterator();
        while (keywords.next()) |keyword| {
            const name = keyword.key_ptr.*;
            const value = keyword.value_ptr.*;
            for (known_keywords) |known| {
                if (std.mem.eql(u8, name, known)) break;
            } else return self.schemaProblem("uses the keyword {s}, which zui_assist does not check", .{name});
            if (std.mem.eql(u8, name, "type")) {
                if (value != .string) return self.schemaProblem("names a type that is not a string", .{});
                for (known_types) |known| {
                    if (std.mem.eql(u8, value.string, known)) break;
                } else return self.schemaProblem("uses the type {s}, which zui_assist does not check", .{value.string});
            } else if (std.mem.eql(u8, name, "properties")) {
                if (value != .object) return self.schemaProblem("has properties that are not an object", .{});
                for (value.object.values()) |property| try self.checkSchema(property, depth + 1);
            } else if (std.mem.eql(u8, name, "items")) {
                try self.checkSchema(value, depth + 1);
            } else if (std.mem.eql(u8, name, "additionalProperties")) {
                if (value != .bool) return self.schemaProblem("has additionalProperties that is not true or false", .{});
            } else if (std.mem.eql(u8, name, "required") or std.mem.eql(u8, name, "enum")) {
                if (!isArrayOfStrings(value)) return self.schemaProblem("has {s} that is not a list of strings", .{name});
            } else if (value != .string) {
                return self.schemaProblem("has {s} that is not a string", .{name});
            }
        }
    }

    fn schemaProblem(self: *Validation, comptime problem: []const u8, arguments: anytype) Refused {
        self.message.print("refused: the schema of {s} ", .{self.tool_name}) catch {};
        self.message.print(problem, arguments) catch {};
        return error.Refused;
    }

    fn matches(self: *Validation, schema: Value, instance: Value) Refused!void {
        const keywords = schema.object;
        if (keywords.get("enum")) |choices| {
            const chosen = instance == .string and for (choices.array.items) |choice| {
                if (std.mem.eql(u8, choice.string, instance.string)) break true;
            } else false;
            if (!chosen) {
                self.mismatchStart();
                self.message.writeAll("must be one of ") catch {};
                for (choices.array.items, 0..) |choice, index| self.message.print("{s}{s}", .{ if (index == 0) "" else ", ", choice.string }) catch {};
                return error.Refused;
            }
        }
        if (keywords.get("type")) |expected| {
            if (!hasType(instance, expected.string)) {
                const article: []const u8 = if (std.mem.eql(u8, expected.string, "object") or std.mem.eql(u8, expected.string, "array") or std.mem.eql(u8, expected.string, "integer")) "an" else "a";
                return self.mismatch("must be {s} {s}", .{ article, expected.string });
            }
        }
        switch (instance) {
            .object => |object| try self.objectMatches(keywords, object),
            .array => |array| if (keywords.get("items")) |items| {
                for (array.items, 0..) |item, index| {
                    const outer_len = self.path_len;
                    self.appendPath("[{d}]", .{index});
                    try self.matches(items, item);
                    self.path_len = outer_len;
                }
            },
            else => {},
        }
    }

    fn objectMatches(self: *Validation, keywords: std.json.ObjectMap, object: std.json.ObjectMap) Refused!void {
        if (keywords.get("required")) |required| {
            for (required.array.items) |name| {
                if (!object.contains(name.string)) return self.mismatch("lacks the property {s}", .{name.string});
            }
        }
        const properties = keywords.get("properties");
        const allows_others = if (keywords.get("additionalProperties")) |allowed| allowed.bool else true;
        var members = object.iterator();
        while (members.next()) |member| {
            const name = member.key_ptr.*;
            const property_schema = if (properties) |declared| declared.object.get(name) else null;
            if (property_schema) |property| {
                const outer_len = self.path_len;
                self.appendPath("{s}{s}", .{ if (outer_len == 0) "" else ".", name });
                try self.matches(property, member.value_ptr.*);
                self.path_len = outer_len;
            } else if (!allows_others) {
                return self.mismatch("has the property {s}, which its schema does not allow", .{name});
            }
        }
    }

    fn mismatchStart(self: *Validation) void {
        self.message.print("refused: the arguments of {s} do not match its schema: ", .{self.tool_name}) catch {};
        if (self.path_len == 0) {
            self.message.writeAll("the call ") catch {};
        } else {
            self.message.print("{s} ", .{self.path_buffer[0..self.path_len]}) catch {};
        }
    }

    fn mismatch(self: *Validation, comptime problem: []const u8, arguments: anytype) Refused {
        self.mismatchStart();
        self.message.print(problem, arguments) catch {};
        return error.Refused;
    }

    /// A path too long for the buffer is cut, which only shortens a message.
    fn appendPath(self: *Validation, comptime format: []const u8, arguments: anytype) void {
        const written = std.fmt.bufPrint(self.path_buffer[self.path_len..], format, arguments) catch self.path_buffer[self.path_len..];
        self.path_len += written.len;
    }
};

fn isArrayOfStrings(value: Value) bool {
    if (value != .array) return false;
    for (value.array.items) |item| {
        if (item != .string) return false;
    }
    return true;
}

fn hasType(instance: Value, expected: []const u8) bool {
    if (std.mem.eql(u8, expected, "object")) return instance == .object;
    if (std.mem.eql(u8, expected, "array")) return instance == .array;
    if (std.mem.eql(u8, expected, "string")) return instance == .string;
    if (std.mem.eql(u8, expected, "boolean")) return instance == .bool;
    if (std.mem.eql(u8, expected, "number")) return instance == .integer or instance == .float or instance == .number_string;
    return switch (instance) {
        .integer => true,
        .float => |float| @floor(float) == float,
        .number_string => |digits| std.json.isNumberFormattedLikeAnInteger(digits),
        else => false,
    };
}
