/// The app's own components, each with a `preview` that the tests check and
/// `zig build look` draws.
pub const Components = struct {
    pub const choice_card = @import("components/choice_card.zig");
};
