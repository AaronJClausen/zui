/// `of(.rest, .pixels)` -> `rest.pixels.txt`
pub fn of(comptime scene: anytype, comptime placement: anytype) []const u8 {
    return @embedFile(@tagName(scene) ++ "." ++ @tagName(placement) ++ ".txt");
}
