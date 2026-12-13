const std = @import("std");
const zui = @import("zui");

/// Data from another application dragged over a window. Every `entered` is
/// followed by a `left`, a drop's included, since its data may never come.
/// Positions are in surface coordinates.
pub const OutsideDrag = struct {
    kinds: zui.DataKinds = .initEmpty(),
    position: [2]f32 = .{ 0, 0 },
    modifiers: zui.Modifiers = .{},
    is_over: bool = false,

    /// Null when nothing changed.
    pub fn moveTo(self: *OutsideDrag, position: [2]f32, modifiers: zui.Modifiers, at: zui.Instant) ?zui.Event {
        const was_over = self.is_over;
        if (was_over and std.meta.eql(self.position, position) and self.modifiers == modifiers) return null;
        self.is_over = true;
        self.position = position;
        self.modifiers = modifiers;
        return self.event(if (was_over) .moved else .entered, at);
    }

    /// Null when it was not over the window.
    pub fn leave(self: *OutsideDrag, at: zui.Instant) ?zui.Event {
        if (!self.is_over) return null;
        self.is_over = false;
        return self.event(.left, at);
    }

    fn event(self: *const OutsideDrag, phase: zui.DragOver.Phase, at: zui.Instant) zui.Event {
        return .{ .drag_over = .{ .phase = phase, .position = self.position, .kinds = self.kinds, .modifiers = self.modifiers, .at = at } };
    }
};

test "a drag enters once, moves when its position or modifiers change, and leaves once" {
    var drag: OutsideDrag = .{ .kinds = .initOne(.text) };
    try std.testing.expectEqual(null, drag.leave(.zero));
    const entered = drag.moveTo(.{ 1, 2 }, .{}, .zero).?.drag_over;
    try std.testing.expectEqual(zui.DragOver{ .phase = .entered, .position = .{ 1, 2 }, .kinds = .initOne(.text), .at = .zero }, entered);
    try std.testing.expectEqual(null, drag.moveTo(.{ 1, 2 }, .{}, .zero));
    try std.testing.expectEqual(zui.DragOver.Phase.moved, drag.moveTo(.{ 1, 2 }, .{ .control = true }, .zero).?.drag_over.phase);
    try std.testing.expectEqual([2]f32{ 3, 4 }, drag.moveTo(.{ 3, 4 }, .{ .control = true }, .zero).?.drag_over.position);
    const left = drag.leave(.zero).?.drag_over;
    try std.testing.expectEqual(zui.DragOver.Phase.left, left.phase);
    try std.testing.expectEqual([2]f32{ 3, 4 }, left.position);
    try std.testing.expectEqual(null, drag.leave(.zero));
}
