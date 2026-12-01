const std = @import("std");
const testing = std.testing;
const zui_assist = @import("zui_assist.zig");

const berth_schema =
    \\{"type":"object","description":"Berths a vessel.","properties":{
    \\  "vessel":{"type":"integer"},
    \\  "berth":{"type":"integer","title":"Berth"},
    \\  "draught":{"type":"number"},
    \\  "pilot":{"type":"boolean"},
    \\  "tide":{"type":"string","enum":["rising","falling"]},
    \\  "crew":{"type":"array","items":{"type":"object","properties":{"name":{"type":"string"}},"required":["name"]}}
    \\},"required":["vessel","berth"],"additionalProperties":false}
;

fn conversationWith(tools: []const zui_assist.Tool) zui_assist.Conversation {
    return .{ .turn = @enumFromInt(1), .instructions = "", .messages = &.{}, .tools = tools };
}

const berth_tools = [_]zui_assist.Tool{.{ .name = "berth", .description = "Berths a vessel.", .parameters = berth_schema }};

fn expectAccepted(arguments: []const u8) !void {
    var scratch: [64 * 1024]u8 = undefined;
    var checker: zui_assist.ToolCallChecker = .init(&scratch);
    const conversation = conversationWith(&berth_tools);
    const verdict = checker.check(&conversation, .{ .id = "c1", .name = "berth", .arguments = arguments });
    if (verdict == .refused) {
        std.debug.print("refused {s}: {s}\n", .{ arguments, verdict.refused.message() });
        return error.TestUnexpectedResult;
    }
    try testing.expectEqualStrings("berth", verdict.accepted.name);
}

fn expectRefused(tools: []const zui_assist.Tool, name: []const u8, arguments: []const u8, reason: zui_assist.ToolCallRefusal.Reason, message: []const u8) !void {
    var scratch: [64 * 1024]u8 = undefined;
    var checker: zui_assist.ToolCallChecker = .init(&scratch);
    const conversation = conversationWith(tools);
    const verdict = checker.check(&conversation, .{ .id = "c1", .name = name, .arguments = arguments });
    try testing.expect(verdict == .refused);
    try testing.expectEqual(reason, verdict.refused.reason);
    try testing.expectEqualStrings(message, verdict.refused.message());
}

test "a call whose arguments match each supported keyword is accepted" {
    try expectAccepted(
        \\{"vessel":4812,"berth":4,"draught":7.5,"pilot":true,"tide":"rising","crew":[{"name":"Ama"},{"name":"Iver"}]}
    );
    try expectAccepted(
        \\{"vessel":4812,"berth":4.0,"draught":7}
    );
}

test "a call of a tool outside the conversation is refused, naming its tools" {
    try expectRefused(&berth_tools, "unberth", "{}", .unknown_tool, "refused: there is no tool named unberth; the tools are berth");
}

test "arguments that are not JSON are refused" {
    try expectRefused(&berth_tools, "berth", "{\"vessel\":", .arguments_not_json, "refused: the arguments of berth are not JSON");
}

test "arguments that do not match the schema are refused, saying where" {
    try expectRefused(&berth_tools, "berth", "[]", .arguments_do_not_match, "refused: the arguments of berth do not match its schema: the call must be an object");
    try expectRefused(&berth_tools, "berth", "{\"vessel\":4812}", .arguments_do_not_match, "refused: the arguments of berth do not match its schema: the call lacks the property berth");
    try expectRefused(&berth_tools, "berth", "{\"vessel\":4812,\"berth\":4.5}", .arguments_do_not_match, "refused: the arguments of berth do not match its schema: berth must be an integer");
    try expectRefused(&berth_tools, "berth", "{\"vessel\":4812,\"berth\":4,\"draught\":\"deep\"}", .arguments_do_not_match, "refused: the arguments of berth do not match its schema: draught must be a number");
    try expectRefused(&berth_tools, "berth", "{\"vessel\":4812,\"berth\":4,\"pilot\":1}", .arguments_do_not_match, "refused: the arguments of berth do not match its schema: pilot must be a boolean");
    try expectRefused(&berth_tools, "berth", "{\"vessel\":4812,\"berth\":4,\"tide\":\"slack\"}", .arguments_do_not_match, "refused: the arguments of berth do not match its schema: tide must be one of rising, falling");
    try expectRefused(&berth_tools, "berth", "{\"vessel\":4812,\"berth\":4,\"crew\":[{\"name\":\"Ama\"},{\"rank\":2}]}", .arguments_do_not_match, "refused: the arguments of berth do not match its schema: crew[1] lacks the property name");
    try expectRefused(&berth_tools, "berth", "{\"vessel\":4812,\"berth\":4,\"crew\":[{\"name\":7}]}", .arguments_do_not_match, "refused: the arguments of berth do not match its schema: crew[0].name must be a string");
    try expectRefused(&berth_tools, "berth", "{\"vessel\":4812,\"berth\":4,\"captain\":\"Ama\"}", .arguments_do_not_match, "refused: the arguments of berth do not match its schema: the call has the property captain, which its schema does not allow");
}

test "a schema with a keyword the checker does not check refuses every call" {
    const tools = [_]zui_assist.Tool{.{ .name = "berth", .description = "", .parameters = "{\"type\":\"object\",\"properties\":{\"berth\":{\"type\":\"integer\",\"minimum\":1}}}" }};
    try expectRefused(&tools, "berth", "{\"berth\":4}", .schema_not_supported, "refused: the schema of berth uses the keyword minimum, which zui_assist does not check");
    try expectRefused(&tools, "berth", "{}", .schema_not_supported, "refused: the schema of berth uses the keyword minimum, which zui_assist does not check");

    const union_type = [_]zui_assist.Tool{.{ .name = "berth", .description = "", .parameters = "{\"type\":[\"integer\",\"null\"]}" }};
    try expectRefused(&union_type, "berth", "4", .schema_not_supported, "refused: the schema of berth names a type that is not a string");

    const not_json = [_]zui_assist.Tool{.{ .name = "berth", .description = "", .parameters = "{type:object}" }};
    try expectRefused(&not_json, "berth", "{}", .schema_not_supported, "refused: the schema of berth is not JSON");
}

test "a schema nested deeper than the checker goes is refused" {
    var schema: [16 * (zui_assist.max_schema_depth + 1) + 2]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&schema);
    for (0..zui_assist.max_schema_depth + 1) |_| try writer.writeAll("{\"items\":");
    try writer.writeAll("{}");
    for (0..zui_assist.max_schema_depth + 1) |_| try writer.writeAll("}");
    const tools = [_]zui_assist.Tool{.{ .name = "nested", .description = "", .parameters = writer.buffered() }};
    try expectRefused(&tools, "nested", "[]", .schema_not_supported, "refused: the schema of nested nests deeper than 32");
}

test "a call that does not fit the scratch is refused, not cut" {
    var scratch: [64]u8 = undefined;
    var checker: zui_assist.ToolCallChecker = .init(&scratch);
    const conversation = conversationWith(&berth_tools);
    const verdict = checker.check(&conversation, .{ .id = "c1", .name = "berth", .arguments = "{\"vessel\":4812,\"berth\":4}" });
    try testing.expectEqual(zui_assist.ToolCallRefusal.Reason.too_large, verdict.refused.reason);
    try testing.expectEqualStrings("refused: the schema of berth does not fit the 64 bytes zui_assist checks a call in", verdict.refused.message());
}
