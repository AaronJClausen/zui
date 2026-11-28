const std = @import("std");
const zui_design = @import("zui_design");
const describe = @import("describe.zig");
const examination_file = @import("examination.zig");
const session_file = @import("session.zig");
const verdicts_file = @import("verdicts.zig");

const Writer = std.Io.Writer;
const StoredFinding = examination_file.StoredFinding;
const Status = session_file.Status;

/// What a report is called and where it finds its images.
pub const ReportOptions = struct {
    title: []const u8 = "Appearance review",
    /// Where the report finds each permutation's image, relative to the
    /// report, as `imageFileName` names it.
    image_directory: []const u8 = "images",
};

/// The file permutation `index`'s image is saved in: the hash of its key,
/// so it keeps its name while the components around it change.
pub fn imageFileName(comptime Reviewed: type, index: usize, buffer: *[20]u8) []const u8 {
    var key_buffer: [verdicts_file.max_key_bytes + 1]u8 = undefined;
    const key = session_file.Session(Reviewed).keyText(index, &key_buffer);
    return std.fmt.bufPrint(buffer, "{x:0>16}.png", .{std.hash.Wyhash.hash(0, key)}) catch unreachable;
}

/// What `writeCheck` found: the permutations it fails on, by why.
pub const CheckSummary = struct {
    checked: u32 = 0,
    /// Without a verdict, or with one given when it drew something else.
    asked: u32 = 0,
    flagged: u32 = 0,
    failing_audit: u32 = 0,
    /// Verdicts or findings left out for want of room.
    left_out: u32 = 0,

    /// True when every permutation is accepted, the audit found nothing
    /// and nothing was left out.
    pub fn passes(summary: CheckSummary) bool {
        return summary.asked == 0 and summary.flagged == 0 and summary.failing_audit == 0 and summary.left_out == 0;
    }
};

/// Writes a line for every permutation that is stale, unanswered, flagged
/// or failing the audit, with its findings, and the totals: what a CI step
/// prints before it fails.
pub fn writeCheck(comptime Reviewed: type, examination: anytype, session: *const session_file.Session(Reviewed), writer: *Writer) Writer.Error!CheckSummary {
    var summary: CheckSummary = .{ .checked = Reviewed.count };
    for (0..Reviewed.count) |index| {
        const status = session.status(index);
        const result = examination.results[index];
        summary.asked += @intFromBool(status.asked());
        summary.flagged += @intFromBool(status == .flagged);
        summary.failing_audit += @intFromBool(result.failsAudit());
        if (!status.asked() and status != .flagged and !result.failsAudit()) continue;
        try writer.print("{t}{s}: {f}\n", .{ status, if (result.failsAudit()) ", failing the audit" else "", Reviewed.key(index) });
        for (examination.findingsOf(index)) |stored| {
            try writer.writeAll("    ");
            try describe.writeFinding(writer, stored);
            try writer.writeByte('\n');
        }
        if (result.findings_dropped != 0) try writer.print("    and {d} more, past the room\n", .{result.findings_dropped});
    }
    summary.left_out = examination.findings_dropped + session.verdicts.dropped + session.verdicts.keys_too_long;
    try writer.print("{d} permutations: {d} stale or unanswered, {d} flagged, {d} failing the audit", .{ summary.checked, summary.asked, summary.flagged, summary.failing_audit });
    if (summary.left_out != 0) try writer.print(", {d} verdicts or findings left out for want of room", .{summary.left_out});
    try writer.writeAll(if (summary.passes()) "; the review passes\n" else "; the review fails\n");
    return summary;
}

/// The report of a review in Markdown: what needs work, by component and
/// then by the axes that bring it, each permutation with its image, its
/// verdict and the findings it does not share with its defaults.
pub fn writeMarkdown(comptime Reviewed: type, examination: anytype, session: *const session_file.Session(Reviewed), writer: *Writer, options: ReportOptions) Writer.Error!void {
    var document: Document = .{ .writer = writer, .format = .markdown };
    try writeReport(Reviewed, examination, session, &document, options);
}

/// The same report as `writeMarkdown`, as an HTML page.
pub fn writeHtml(comptime Reviewed: type, examination: anytype, session: *const session_file.Session(Reviewed), writer: *Writer, options: ReportOptions) Writer.Error!void {
    var document: Document = .{ .writer = writer, .format = .html };
    try writeReport(Reviewed, examination, session, &document, options);
}

fn writeReport(comptime Reviewed: type, examination: anytype, session: *const session_file.Session(Reviewed), document: *Document, options: ReportOptions) Writer.Error!void {
    try document.begin(options.title);
    try document.heading(1, "{s}", .{options.title});
    const counts = session.counts();
    try document.paragraph("`{t}`, {d} components, {d} permutations: {d} accepted, {d} flagged, {d} stale, {d} unanswered; {d} fail the audit.", .{
        Reviewed.level,
        Reviewed.component_count,
        Reviewed.count,
        counts.accepted,
        counts.flagged,
        counts.stale,
        counts.unanswered,
        failingAudit(examination, 0, Reviewed.count),
    });
    const left_out = examination.findings_dropped + session.verdicts.dropped + session.verdicts.keys_too_long;
    if (left_out != 0) try document.paragraph("{d} findings and {d} verdicts were left out for want of room.", .{ examination.findings_dropped, session.verdicts.dropped + session.verdicts.keys_too_long });

    for (0..Reviewed.component_count) |component| {
        const first = Reviewed.starts[component];
        const end = Reviewed.starts[component + 1];
        try document.heading(2, "`{s}`", .{Reviewed.componentName(component)});
        var component_counts: session_file.Counts = .{};
        for (first..end) |index| switch (session.status(index)) {
            inline else => |found| @field(component_counts, @tagName(found)) += 1,
        };
        try document.paragraph("{d} permutations: {d} accepted, {d} flagged, {d} stale, {d} unanswered; {d} fail the audit.", .{
            end - first,
            component_counts.accepted,
            component_counts.flagged,
            component_counts.stale,
            component_counts.unanswered,
            failingAudit(examination, first, end),
        });
        var listed_any = false;
        for (first..end) |group_start| {
            if (!listed(Reviewed, examination, session, group_start)) continue;
            const axes = Reviewed.permutation(group_start).axes;
            const seen_before = for (first..group_start) |earlier| {
                if (listed(Reviewed, examination, session, earlier) and std.meta.eql(Reviewed.permutation(earlier).axes, axes)) break true;
            } else false;
            if (seen_before) continue;
            listed_any = true;
            var label_buffer: [256]u8 = undefined;
            var label: Writer = .fixed(&label_buffer);
            describe.writeAxesAwayFromDefaults(&label, axes) catch {};
            if (std.meta.eql(axes, zui_design.Axes{})) try document.heading(3, "At the defaults", .{}) else try document.heading(3, "Under {s}", .{label.buffered()});
            try document.beginList();
            for (group_start..end) |index| {
                if (!listed(Reviewed, examination, session, index) or !std.meta.eql(Reviewed.permutation(index).axes, axes)) continue;
                try writeEntry(Reviewed, examination, session, document, options, index);
            }
            try document.endList();
        }
        if (!listed_any) try document.paragraph("Every permutation is accepted, and the audit found nothing.", .{});
    }
    try document.end();
}

fn failingAudit(examination: anytype, first: usize, end: usize) usize {
    var failing: usize = 0;
    for (examination.results[first..end]) |result| failing += @intFromBool(result.failsAudit());
    return failing;
}

fn listed(comptime Reviewed: type, examination: anytype, session: *const session_file.Session(Reviewed), index: usize) bool {
    if (session.status(index) != .accepted) return true;
    if (examination.results[index].findings_dropped != 0) return true;
    for (examination.findingsOf(index)) |stored| if (!atDefaultsToo(Reviewed, examination, index, stored)) return true;
    return false;
}

/// True when the permutation's defaults, of the same preview, find the same
/// check on the same element: the trouble is not its axes'.
fn atDefaultsToo(comptime Reviewed: type, examination: anytype, index: usize, stored: StoredFinding) bool {
    const defaults = Reviewed.defaultsOf(index) orelse return false;
    if (defaults == index) return false;
    for (examination.findingsOf(defaults)) |at_defaults| {
        if (at_defaults.finding.check() == stored.finding.check() and at_defaults.finding.id == stored.finding.id and at_defaults.finding.element == stored.finding.element) return true;
    }
    return false;
}

fn writeEntry(comptime Reviewed: type, examination: anytype, session: *const session_file.Session(Reviewed), document: *Document, options: ReportOptions, index: usize) Writer.Error!void {
    const status = session.status(index);
    const key = Reviewed.key(index);
    var line_buffer: [1024]u8 = undefined;
    var line: Writer = .fixed(&line_buffer);
    line.print("**{s}**: {s}", .{ key.preview, statusText(status) }) catch {};
    if (session.verdictOf(index)) |verdict| {
        if (verdict.remark_len != 0) line.print(", \"{s}\"", .{verdict.remark()}) catch {};
        if (verdict.region) |region| line.print(" over {d}, {d}, {d}x{d}", .{ region.x, region.y, region.width, region.height }) catch {};
    }
    try document.beginItem("{s}", .{line.buffered()});
    var image_buffer: [20]u8 = undefined;
    try document.image(key.preview, options.image_directory, imageFileName(Reviewed, index, &image_buffer));
    const findings = examination.findingsOf(index);
    var shared: usize = 0;
    var opened = false;
    for (findings) |stored| {
        if (atDefaultsToo(Reviewed, examination, index, stored)) {
            shared += 1;
            continue;
        }
        if (!opened) try document.beginList();
        opened = true;
        var finding_buffer: [512]u8 = undefined;
        var finding_line: Writer = .fixed(&finding_buffer);
        describe.writeFinding(&finding_line, stored) catch {};
        try document.beginItem("{s}", .{finding_line.buffered()});
        try document.endItem();
    }
    const dropped = examination.results[index].findings_dropped;
    if (shared != 0 or dropped != 0) {
        if (!opened) try document.beginList();
        opened = true;
        if (shared != 0) {
            try document.beginItem("and {d} found at the defaults too", .{shared});
            try document.endItem();
        }
        if (dropped != 0) {
            try document.beginItem("and {d} more, past the room", .{dropped});
            try document.endItem();
        }
    }
    if (opened) try document.endList();
    try document.endItem();
}

fn statusText(status: Status) []const u8 {
    return switch (status) {
        .accepted => "accepted",
        .flagged => "flagged",
        .stale => "stale, drawn differently since its verdict",
        .unanswered => "unanswered",
    };
}

/// A report written once in Markdown's inline syntax, `code` and
/// **strong**, which an HTML document translates.
const Document = struct {
    writer: *Writer,
    format: enum { markdown, html },
    list_depth: u8 = 0,
    /// A Markdown block ended, so the next one starts after a blank line.
    block_ended: bool = false,

    fn startBlock(document: *Document) Writer.Error!void {
        if (document.block_ended) try document.writer.writeByte('\n');
        document.block_ended = false;
    }

    fn begin(document: *Document, title: []const u8) Writer.Error!void {
        if (document.format == .markdown) return;
        try document.writer.writeAll("<!doctype html>\n<html lang=\"en\">\n<meta charset=\"utf-8\">\n<title>");
        try writeEscaped(document.writer, title);
        try document.writer.writeAll("</title>\n<style>\n  body { font: 16px/1.5 system-ui, sans-serif; margin: 2rem auto; max-width: 64rem; padding: 0 1rem; }\n  img { display: block; max-width: 28rem; margin: 0.5rem 0; border: 1px solid #8884; }\n  code { font-size: 0.9em; }\n</style>\n");
    }

    fn end(document: *Document) Writer.Error!void {
        if (document.format == .html) try document.writer.writeAll("</html>\n");
    }

    fn heading(document: *Document, level: u8, comptime format: []const u8, arguments: anytype) Writer.Error!void {
        switch (document.format) {
            .markdown => {
                try document.startBlock();
                try document.writer.splatByteAll('#', level);
                try document.writer.writeByte(' ');
                try document.phrase(format, arguments);
                try document.writer.writeByte('\n');
                document.block_ended = true;
            },
            .html => {
                try document.writer.print("<h{d}>", .{level});
                try document.phrase(format, arguments);
                try document.writer.print("</h{d}>\n", .{level});
            },
        }
    }

    fn paragraph(document: *Document, comptime format: []const u8, arguments: anytype) Writer.Error!void {
        switch (document.format) {
            .markdown => try document.startBlock(),
            .html => try document.writer.writeAll("<p>"),
        }
        try document.phrase(format, arguments);
        try document.writer.writeAll(if (document.format == .html) "</p>\n" else "\n");
        document.block_ended = true;
    }

    fn beginList(document: *Document) Writer.Error!void {
        switch (document.format) {
            .markdown => if (document.list_depth == 0) try document.startBlock(),
            .html => try document.writer.writeAll("<ul>\n"),
        }
        document.list_depth += 1;
    }

    fn endList(document: *Document) Writer.Error!void {
        document.list_depth -= 1;
        switch (document.format) {
            .markdown => document.block_ended = document.list_depth == 0,
            .html => try document.writer.writeAll("</ul>\n"),
        }
    }

    fn indent(document: *Document) Writer.Error!void {
        try document.writer.splatByteAll(' ', 2 * (document.list_depth - 1));
    }

    fn beginItem(document: *Document, comptime format: []const u8, arguments: anytype) Writer.Error!void {
        switch (document.format) {
            .markdown => {
                try document.indent();
                try document.writer.writeAll("- ");
                try document.phrase(format, arguments);
                try document.writer.writeByte('\n');
            },
            .html => {
                try document.writer.writeAll("<li>");
                try document.phrase(format, arguments);
            },
        }
    }

    fn endItem(document: *Document) Writer.Error!void {
        if (document.format == .html) try document.writer.writeAll("</li>\n");
    }

    fn image(document: *Document, alternative: []const u8, directory: []const u8, name: []const u8) Writer.Error!void {
        switch (document.format) {
            .markdown => {
                try document.indent();
                try document.writer.print("  ![{s}]({s}/{s})\n", .{ alternative, directory, name });
            },
            .html => {
                try document.writer.writeAll("\n<img alt=\"");
                try writeEscaped(document.writer, alternative);
                try document.writer.writeAll("\" src=\"");
                try writeEscaped(document.writer, directory);
                try document.writer.writeByte('/');
                try writeEscaped(document.writer, name);
                try document.writer.writeAll("\">\n");
            },
        }
    }

    fn phrase(document: *Document, comptime format: []const u8, arguments: anytype) Writer.Error!void {
        if (document.format == .markdown) return document.writer.print(format, arguments);
        var buffer: [2048]u8 = undefined;
        var formatted: Writer = .fixed(&buffer);
        formatted.print(format, arguments) catch {};
        try writeInlineHtml(document.writer, formatted.buffered());
    }
};

fn writeInlineHtml(writer: *Writer, text: []const u8) Writer.Error!void {
    var in_code = false;
    var in_strong = false;
    var index: usize = 0;
    while (index < text.len) : (index += 1) {
        if (text[index] == '`') {
            try writer.writeAll(if (in_code) "</code>" else "<code>");
            in_code = !in_code;
        } else if (!in_code and std.mem.startsWith(u8, text[index..], "**")) {
            try writer.writeAll(if (in_strong) "</strong>" else "<strong>");
            in_strong = !in_strong;
            index += 1;
        } else {
            try writeEscaped(writer, text[index..][0..1]);
        }
    }
}

fn writeEscaped(writer: *Writer, text: []const u8) Writer.Error!void {
    for (text) |byte| switch (byte) {
        '&' => try writer.writeAll("&amp;"),
        '<' => try writer.writeAll("&lt;"),
        '>' => try writer.writeAll("&gt;"),
        '"' => try writer.writeAll("&quot;"),
        else => try writer.writeByte(byte),
    };
}
