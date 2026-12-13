/// What a design is for. An application that offers several designs groups
/// them by kind, in this order.
pub const Kind = enum { desktop, application, website, game };

/// The kind of software a design is for.
pub const Profile = struct {
    kind: Kind,
};
