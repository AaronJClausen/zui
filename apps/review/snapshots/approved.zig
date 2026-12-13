pub fn of(comptime file: []const u8) []const u8 {
    return @embedFile(file);
}
