const std = @import("std");

const tolerance = 1e-3;
const most_pixels = 1 << 30;

/// The columns of a grid of tiles that share a row's width, each a whole number of device pixels.
///
/// ```zig
/// const columns = columnsOf(room, 128, 8, scale);
/// for (0..columns.count) |column| place(columns.start(column), columns.width(column));
/// ```
pub const Columns = struct {
    count: u32,
    room_pixels: u32,
    gap_pixels: u32,
    scale: f32,

    /// The space between two columns, in layout units.
    pub fn gap(columns: Columns) f32 {
        return @as(f32, @floatFromInt(columns.gap_pixels)) / columns.scale;
    }

    /// Where a column begins, from the start of the room.
    pub fn start(columns: Columns, index: u32) f32 {
        return @as(f32, @floatFromInt(columns.startPixels(index))) / columns.scale;
    }

    /// The width of a column, which no other column differs from by more than a pixel.
    pub fn width(columns: Columns, index: u32) f32 {
        return @as(f32, @floatFromInt(columns.widthPixels(index))) / columns.scale;
    }

    /// What every column's width is on average.
    pub fn meanWidth(columns: Columns) f32 {
        const cells = @as(f32, @floatFromInt(columns.room_pixels + columns.gap_pixels)) / @as(f32, @floatFromInt(columns.count));
        return (cells - @as(f32, @floatFromInt(columns.gap_pixels))) / columns.scale;
    }

    /// The least width of any column.
    pub fn narrowest(columns: Columns) f32 {
        return @as(f32, @floatFromInt(columns.narrowestPixels())) / columns.scale;
    }

    fn startPixels(columns: Columns, index: u32) u32 {
        const cells = @as(u64, columns.room_pixels) + columns.gap_pixels;
        const count: u64 = columns.count;
        return @intCast((2 * index * cells + count) / (2 * count));
    }

    fn widthPixels(columns: Columns, index: u32) u32 {
        return columns.startPixels(index + 1) - columns.gap_pixels - columns.startPixels(index);
    }

    fn narrowestPixels(columns: Columns) u32 {
        return (columns.room_pixels + columns.gap_pixels) / columns.count - columns.gap_pixels;
    }
};

/// As many columns as leave each one at least `least_width` wide, and always one, however narrow the room.
pub fn columnsOf(room: f32, least_width: f32, gap: f32, scale: f32) Columns {
    std.debug.assert(scale > 0 and least_width > 0);
    const room_pixels = pixelsBelow(room * scale);
    const gap_pixels: u32 = @intFromFloat(@round(std.math.clamp(gap * scale, 0, most_pixels)));
    const least_pixels = @max(1, pixelsAbove(least_width * scale));
    return .{
        .count = @max(1, (room_pixels + gap_pixels) / (least_pixels + gap_pixels)),
        .room_pixels = room_pixels,
        .gap_pixels = gap_pixels,
        .scale = scale,
    };
}

fn pixelsBelow(value: f32) u32 {
    return @intFromFloat(@floor(std.math.clamp(value + tolerance, 0, most_pixels)));
}

fn pixelsAbove(value: f32) u32 {
    return @intFromFloat(@ceil(std.math.clamp(value - tolerance, 0, most_pixels)));
}

/// What the rows of tiles are made of: each tile is a picture of `aspect` (width over height), a gap, then a caption.
pub const RowSpec = struct {
    aspect: f32,
    caption_gap: f32,
    caption_height: f32,
    gap: f32,
    tile_count: u32,
};

/// Columns and rows of tiles.
pub const Grid = struct {
    columns: Columns,
    picture_height: f32,
    caption_gap: f32,
    caption_height: f32,
    tile_height: f32,
    gap: f32,
    pitch: f32,
    row_count: u32,

    pub fn rowOf(grid: Grid, position: u32) u32 {
        return position / grid.columns.count;
    }

    pub fn firstPositionIn(grid: Grid, row: u32) u32 {
        return row * grid.columns.count;
    }

    /// The height of what the rows fill, with the gap before the first and after the last.
    pub fn contentHeight(grid: Grid) f32 {
        return @as(f32, @floatFromInt(grid.row_count)) * grid.pitch + grid.gap;
    }

    pub fn maxOffset(grid: Grid, viewport_height: f32) f32 {
        return @max(0, grid.contentHeight() - viewport_height);
    }

    /// The scroll offset that shows a row first in view, with the gap above it.
    pub fn rowTop(grid: Grid, row: u32) f32 {
        return @as(f32, @floatFromInt(row)) * grid.pitch;
    }

    /// The first row any of which a scroll offset shows.
    pub fn firstRowInView(grid: Grid, offset: f32) u32 {
        const below_first_bottom = offset - grid.gap - grid.tile_height;
        if (below_first_bottom < 0) return 0;
        return @min(grid.row_count -| 1, @as(u32, @intFromFloat(@floor(below_first_bottom / grid.pitch))) + 1);
    }

    /// The first photo a scroll offset shows, which `offsetKeeping` puts in view again once the columns or the pitch change.
    pub fn leadAt(grid: Grid, offset: f32) u32 {
        return grid.firstPositionIn(grid.firstRowInView(offset));
    }

    /// The scroll offset that shows `lead` in a row at the top, within what the viewport can scroll to.
    pub fn offsetKeeping(grid: Grid, lead: u32, viewport_height: f32) f32 {
        return std.math.clamp(grid.rowTop(grid.rowOf(lead)), 0, grid.maxOffset(viewport_height));
    }
};

/// Heights are left as they come: the layout rounds each edge to a device pixel, and a pitch snapped here would drift from it row by row.
pub fn gridOf(columns: Columns, spec: RowSpec) Grid {
    std.debug.assert(spec.aspect > 0);
    const picture_height = columns.meanWidth() / spec.aspect;
    const tile_height = picture_height + spec.caption_gap + spec.caption_height;
    return .{
        .columns = columns,
        .picture_height = picture_height,
        .caption_gap = spec.caption_gap,
        .caption_height = spec.caption_height,
        .tile_height = tile_height,
        .gap = spec.gap,
        .pitch = tile_height + spec.gap,
        .row_count = (spec.tile_count + columns.count - 1) / columns.count,
    };
}
