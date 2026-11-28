/// The scripted review's `file`, as `zig build approve` wrote it:
/// `session.verdicts.zon`, `session.markdown.txt` or `session.html`.
pub fn of(comptime file: []const u8) []const u8 {
    return @embedFile(file);
}
