const std = @import("std");
const Rect = @import("style.zig").Rect;

/// What an element is to an assistive technology, which a host maps to
/// the platform's nearest control type.
pub const Role = enum(u8) {
    group,
    button,
    link,
    checkbox,
    /// On or off, as a switch.
    toggle,
    radio,
    slider,
    progress_bar,
    text_field,
    /// A button that opens a list to choose from.
    combo_box,
    list_box,
    /// One choice in a `list_box`.
    option,
    label,
    heading,
    image,
    dialog,
    scroll_area,
    /// A list of commands, opened from a button or as a context menu.
    menu,
    /// One command in a `menu`; checked when it turns something on or off.
    menu_item,
    /// Text that describes the element it floats beside.
    tooltip,
    /// A message announced as it appears, as a toast is.
    status,
};

/// A slider's or a progress bar's position in its range.
pub const Range = struct {
    value: f64,
    min: f64 = 0,
    max: f64 = 1,
    /// What one `adjust` step moves it by; 0 when it moves continuously.
    step: f64 = 0,
};

pub const Value = union(enum) {
    none,
    /// A text field's contents, or a combo box's choice. Copied when the
    /// element is declared.
    text: []const u8,
    range: Range,
};

/// ```zig
/// .state = .{ .checked = .of(autosave) }
/// .state = .{ .checked = if (chosen == 0) .unchecked else if (chosen == files.len) .checked else .mixed }
/// ```
pub const Checked = enum(u2) {
    /// It cannot be checked.
    none,
    unchecked,
    checked,
    /// Some of what it stands for is checked, and some is not.
    mixed,

    /// Null for what cannot be checked.
    pub fn of(is_checked: ?bool) Checked {
        return if (is_checked) |known| (if (known) .checked else .unchecked) else .none;
    }
};

pub const Expanded = enum(u2) {
    /// It neither expands nor collapses.
    none,
    collapsed,
    expanded,

    /// Null for what neither expands nor collapses.
    pub fn of(is_expanded: ?bool) Expanded {
        return if (is_expanded) |known| (if (known) .expanded else .collapsed) else .none;
    }
};

pub const State = packed struct {
    checked: Checked = .none,
    expanded: Expanded = .none,
    selected: bool = false,
    /// Also set by the element's own `disabled`.
    disabled: bool = false,
    /// Set by zui from the current focus.
    focused: bool = false,
};

/// What an assistive technology can ask an element to do.
pub const ActionKind = enum(u8) {
    /// Answered by `clicked`.
    invoke,
    /// Moves focus to the element, as Tab would.
    focus,
    /// Answered by `adjusted`.
    adjust,
    /// Answered by `manipulation`.
    scroll,
    /// Answered by `contextRequested`.
    show_menu,
    /// Answered by `dismissed`.
    dismiss,
};

pub const Actions = std.EnumSet(ActionKind);

pub const Action = union(ActionKind) {
    invoke,
    focus,
    /// Steps up (positive) or down, as the arrow keys move a slider.
    adjust: i32,
    /// In layout units, as the wheel's delta: positive moves the view down
    /// and to the right.
    scroll: [2]f32,
    show_menu,
    dismiss,
};

/// The `action` event: an assistive technology's request, which a host
/// reports in the record.
///
/// ```zig
/// builder.append(.{ .action = .{ .target = node.id, .action = .invoke } });
/// ```
pub const ActionEvent = struct {
    /// The `SemanticNode.id` it names.
    target: u64,
    action: Action,
};

/// What `Element.semantics` declares. Ignored without
/// `Config.features.semantics`, so a widget can declare it for every
/// context.
///
/// ```zig
/// ui.open(.{ .id = .of("save"), .focusable = true, .semantics = .{ .role = .button, .label = "Save" } });
/// ```
pub const Semantics = struct {
    role: Role,
    /// Copied when the element is declared.
    label: []const u8 = "",
    value: Value = .none,
    state: State = .{},
    /// Beyond those its flags and gestures report: `invoke` when it is
    /// interactive, `focus` when it is focusable, `scroll` when it
    /// scrolls or pans, and `show_menu` when it takes a long press.
    actions: Actions = .initEmpty(),
    /// A heading's level, 1 for the topmost; 0 when it has none.
    level: u8 = 0,
};

/// The index in the list of the nearest enclosing element with semantics.
/// Four bytes, where `?u32` takes eight.
///
/// ```zig
/// const group = nodes[node.parent.index() orelse return];
/// ```
pub const SemanticParent = enum(u32) {
    /// No element around it has semantics.
    none = std.math.maxInt(u32),
    _,

    pub fn at(node_index: u32) SemanticParent {
        return @enumFromInt(node_index);
    }

    pub fn index(self: SemanticParent) ?u32 {
        return if (self == .none) null else @intFromEnum(self);
    }
};

/// Where a scroll container's view lies over its content, in layout units,
/// as its last layout placed it.
pub const SemanticScroll = struct {
    /// How far the view has moved from the content's start.
    offset: [2]f32,
    /// The size of everything it scrolls over.
    content: [2]f32,
    /// The size of the part it shows.
    viewport: [2]f32,
    /// Horizontal, then vertical.
    axes: [2]bool,
};

/// One accessible element, as `Frame.semantics()` lists it.
pub const SemanticNode = struct {
    id: u64,
    parent: SemanticParent,
    role: Role,
    /// Valid until the frame is released, as `value`'s text is.
    label: []const u8,
    value: Value,
    /// As laid out, untransformed.
    bounds: Rect,
    state: State,
    /// Empty while it is disabled.
    actions: Actions,
    level: u8 = 0,
    /// Null for an element that does not scroll.
    scroll: ?SemanticScroll = null,
};

/// How much of `Frame.semantics()` a window's accessibility bridge holds;
/// zero nodes opens no bridge.
pub const SemanticsCapacity = struct {
    nodes: u32 = 0,
    text_bytes: u32 = 0,
};

/// What a host's `zuiSemantics` had no room for: the nodes past those that
/// fit, cut from the end of the list so what is kept is still a tree, and
/// the label and value bytes cut at a character.
pub const SemanticsDropped = struct {
    nodes: u32 = 0,
    text_bytes: u32 = 0,

    pub fn any(self: SemanticsDropped) bool {
        return self.nodes != 0 or self.text_bytes != 0;
    }
};
