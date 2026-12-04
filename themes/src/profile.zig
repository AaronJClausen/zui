/// What kind of software a design is made for, which an application that
/// offers several designs groups them by, in this order.
pub const Kind = enum { desktop, application, website, game };

/// What a design asks of the application beside its `zui.design.Design`,
/// whose `factors.face` names the face it sets its text in.
pub const Profile = struct {
    kind: Kind,
};
