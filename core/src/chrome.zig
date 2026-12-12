const Rect = @import("style.zig").Rect;

/// What part of a custom title bar an element is to the window manager.
/// `Element.chrome` declares it; `Frame.chromeRegions()` lists it.
///
/// ```zig
/// ui.open(.{ .id = .of("title bar"), .chrome = .title_bar, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(32) } } });
/// defer ui.close();
/// ui.box(.{ .id = .of("close"), .chrome = .close_button, .interactive = true, .decoration = .{ .background = closeBackground(ui) } });
/// ```
pub const ChromeKind = enum(u8) {
    /// A press drags the window, a double click maximizes or restores it,
    /// and a secondary click opens the system's window menu.
    title_bar,
    /// Minimizes the window when a press and its release land on it.
    minimize_button,
    /// Maximizes or restores the window when a press and its release land on it.
    maximize_button,
    /// Closes the window when a press and its release land on it.
    close_button,
    resize_top,
    resize_bottom,
    resize_left,
    resize_right,
    resize_top_left,
    resize_top_right,
    resize_bottom_left,
    resize_bottom_right,
    /// The application's own area inside a title bar, where the pointer
    /// reaches zui as anywhere else. Every interactive, disabled or scrolling
    /// element inside a title bar that declares no chrome is listed as one.
    client,
};

/// One part of a frame's window chrome.
pub const ChromeRegion = struct {
    /// The declaring element's id hash; for a `.client` region, the hash of
    /// the element listed.
    id: u64,
    /// As laid out, in layout units from the surface's top-left, neither
    /// clipped nor transformed.
    bounds: Rect,
    kind: ChromeKind,
};
