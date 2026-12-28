const std = @import("std");
const context = @import("context.zig");
const style = @import("style.zig");
const text = @import("text.zig");
const id = @import("id.zig");
const interaction = @import("interaction.zig");
const input = @import("input.zig");
const record = @import("record.zig");
const trace = @import("trace.zig");
const sources = @import("sources.zig");
const commands = @import("commands.zig");
const surface = @import("surface.zig");
const adopted_device = @import("adopted_device.zig");
const host = @import("host.zig");
const services = @import("services.zig");
const contracts = @import("contracts.zig");
const semantics = @import("semantics.zig");
const chrome = @import("chrome.zig");
const exit = @import("exit.zig");
const sweeps = @import("sweeps.zig");
const streams = @import("streams.zig");
/// Path flattening.
pub const paths = @import("paths.zig");

pub const Context = context.Context;
pub const Config = context.Config;
pub const Limits = context.Limits;
pub const Features = context.Features;
pub const Limit = context.Limit;
pub const Element = context.ElementWith(style.Decoration);
pub const ElementWith = context.ElementWith;
pub const Diagnostics = context.Diagnostics;
/// What `Frame.inspect` reports of an element's declaration and layout.
pub const ElementFlags = context.ElementFlags;

pub const TraceZone = trace.TraceZone;
pub const StatsLevel = @import("stats.zig").StatsLevel;

pub const Invariant = sweeps.Invariant;
pub const SweepFailure = sweeps.SweepFailure;

pub const OptionalCommand = commands.OptionalCommand;
pub const CommandSet = commands.CommandSet;
pub const cornerShapeOf = commands.cornerShapeOf;

pub const PathVerb = paths.PathVerb;
pub const FillRule = paths.FillRule;
pub const Join = paths.Join;
pub const Cap = paths.Cap;
pub const Dashes = paths.Dashes;
pub const PathHit = paths.PathHit;
pub const PathFill = paths.PathFillWith(style.Color);
pub const PathFillWith = paths.PathFillWith;
pub const Stroke = paths.StrokeWith(style.Color, false);
pub const StrokeWith = paths.StrokeWith;
pub const PathStyle = paths.PathStyleWith(style.Color, false);
pub const PathStyleWith = paths.PathStyleWith;
pub const PathPaint = paths.PathPaintWith(style.Color);
pub const PathPaintWith = paths.PathPaintWith;
pub const PathData = paths.PathDataWith(style.Color);
pub const PathDataWith = paths.PathDataWith;
pub const Surface = surface.Surface;
pub const RendererSetup = surface.RendererSetup;
pub const RendererPreferences = surface.RendererPreferences;
pub const PowerPreference = surface.PowerPreference;
pub const AdoptedDevice = adopted_device.AdoptedDevice;
pub const QueueLock = adopted_device.QueueLock;
pub const AdapterId = adopted_device.AdapterId;
pub const QueuePriority = adopted_device.QueuePriority;
pub const SurfaceKind = surface.SurfaceKind;
pub const SurfaceKinds = surface.SurfaceKinds;
pub const OutputFormat = surface.OutputFormat;
pub const OutputFormats = surface.OutputFormats;
pub const declaredOutputFormats = surface.declaredOutputFormats;
pub const sharedOutputFormats = surface.sharedOutputFormats;
pub const PresentPath = surface.PresentPath;
pub const PresentPaths = surface.PresentPaths;
pub const presentPathsOf = surface.presentPathsOf;
pub const declaredPresentPaths = surface.declaredPresentPaths;
pub const sharedPresentPaths = surface.sharedPresentPaths;
pub const ChildPlacement = surface.ChildPlacement;

pub const StreamId = streams.StreamId;
pub const StreamOptions = streams.StreamOptions;
pub const StreamProducerKind = streams.StreamProducerKind;
pub const StreamLayer = streams.StreamLayer;
pub const StreamHandle = streams.StreamHandle;
pub const StreamError = streams.StreamError;
pub const Stream = streams.Stream;
pub const PixelRect = streams.PixelRect;
pub const StreamPlacement = streams.StreamPlacement;
pub const StreamPlacementPath = streams.StreamPlacementPath;
pub const StreamNotLayer = streams.StreamNotLayer;
pub const streamPlacementOf = streams.streamPlacementOf;
pub const StreamProducer = streams.StreamProducer;
pub const StreamFrame = streams.StreamFrame;
pub const NativeStreamTexture = streams.NativeStreamTexture;
pub const StreamLayers = host.StreamLayers;
pub const StreamExport = streams.StreamExport;
pub const OsHandle = streams.OsHandle;
pub const StreamPath = streams.StreamPath;
pub const StreamPaths = streams.StreamPaths;
pub const StreamPathReason = streams.StreamPathReason;
pub const StreamReport = streams.StreamReport;
pub const StreamInput = streams.StreamInput;
pub const StreamRing = @import("stream_ring.zig").StreamRing;

/// Fails to compile, naming the declaration, unless `Renderer` implements
/// the renderer contract. With `zui_render_thread`, `zuiSubmit` may run on
/// a thread other than the one that made the renderer.
///
/// ```zig
/// pub fn config(overrides: zui.Config) zui.Config {
///     comptime zui.checkRenderer(Renderer);
///     var result = overrides;
///     result.commands = Renderer.zui_commands;
///     return result;
/// }
/// ```
pub const checkRenderer = contracts.checkRenderer;

/// Checks a component's `zuiPreviews`, the content it is shown with under
/// review.
pub const checkPreviews = contracts.checkPreviews;

pub const WindowId = host.WindowId;
pub const HostCapabilities = host.HostCapabilities;
pub const WindowOptions = host.WindowOptions;
pub const Driver = host.Driver;
pub const OpenWindowError = host.OpenWindowError;
pub const SystemMaterial = host.SystemMaterial;
pub const TitleBar = host.TitleBar;
pub const FileChange = host.FileChange;
pub const FileChangeSink = host.FileChangeSink;
pub const FileWatchError = host.FileWatchError;
pub const ServiceRequest = services.ServiceRequest;
pub const ServiceError = services.ServiceError;
pub const ServiceFailure = services.ServiceFailure;
pub const ServiceAnswer = services.ServiceAnswer;
pub const ServiceReply = services.ServiceReply;
pub const ServiceSink = services.ServiceSink;
pub const takesServiceReplies = services.takesServiceReplies;
pub const ServiceCall = services.ServiceCall;
pub const RecordedServiceCall = services.RecordedServiceCall;
pub const PopupMenu = services.PopupMenu;
pub const Notification = services.Notification;
pub const FileDialog = services.FileDialog;
pub const FileFilter = services.FileFilter;
pub const MenuItemId = services.MenuItemId;
pub const MenuItem = services.MenuItem;
pub const isOpenableUrl = services.isOpenableUrl;
pub const TimeZoneAnswer = services.TimeZoneAnswer;
pub const isTimeZoneName = services.isTimeZoneName;
pub const longest_time_zone_name = services.longest_time_zone_name;

/// Fails to compile, naming the declaration, unless `Host` implements the
/// host contract.
pub const checkHost = contracts.checkHost;

/// `checkHost` and `checkRenderer`, and fails to compile unless the host
/// offers a present path and a surface kind the renderer takes.
///
/// ```zig
/// comptime zui.checkHostAndRenderer(zui_host.Host, zui_gpu_renderer.Default);
/// ```
pub const checkHostAndRenderer = contracts.checkHostAndRenderer;

/// Fails to compile, naming the declaration, unless `Backend` implements
/// the GPU contract. `gpu` is the `zui_gpu` module, which the core cannot
/// import.
///
/// ```zig
/// comptime zui.checkGpu(VulkanBackend, zui_gpu);
/// ```
pub const checkGpu = contracts.checkGpu;

/// Fails to compile, naming the declaration, unless `Model` implements the
/// model contract. `assist` is the `zui_assist` module, which the core
/// cannot import.
///
/// ```zig
/// comptime zui.checkModel(HarbourModel, zui_assist);
/// ```
pub const checkModel = contracts.checkModel;

pub const Waker = sources.Waker;
pub const Wake = sources.Wake;
pub const EndFrameInfo = sources.EndFrameInfo;
pub const Status = sources.Status;
pub const StatusWithProgress = sources.StatusWithProgress;
pub const Deliveries = sources.Deliveries;

pub const Instant = record.Instant;
pub const FrameParams = record.FrameParams;
pub const FrameRecord = record.FrameRecord;
pub const FrameRecordWith = record.FrameRecordWith;
pub const OriginStarts = record.OriginStarts;
pub const Relay = record.Relay;
pub const RecordBuilder = record.RecordBuilder;
pub const NextFrame = record.NextFrame;
pub const FrameClock = record.FrameClock;
pub const FrameShown = record.FrameShown;
pub const PresentedFrame = record.PresentedFrame;
pub const HostRequests = record.HostRequests;
pub const WindowRequests = record.WindowRequests;
pub const WindowOperation = record.WindowOperation;
pub const FullscreenOn = record.FullscreenOn;
pub const MonitorIndex = input.MonitorIndex;
pub const Cursor = record.Cursor;
pub const TextInputSession = record.TextInputSession;
pub const TextInputRequest = input.TextInputRequest;
pub const TextPurpose = input.TextPurpose;
pub const TextHints = input.TextHints;
pub const EnterKey = input.EnterKey;

pub const SemanticNode = semantics.SemanticNode;
pub const SemanticParent = semantics.SemanticParent;
pub const Semantics = semantics.Semantics;
pub const SemanticRole = semantics.Role;
pub const SemanticValue = semantics.Value;
pub const SemanticRange = semantics.Range;
pub const SemanticState = semantics.State;
pub const SemanticChecked = semantics.Checked;
pub const SemanticExpanded = semantics.Expanded;
pub const SemanticScroll = semantics.SemanticScroll;
pub const Action = semantics.Action;
pub const ActionKind = semantics.ActionKind;
pub const Actions = semantics.Actions;
pub const ActionEvent = semantics.ActionEvent;
pub const SemanticsCapacity = semantics.SemanticsCapacity;
pub const SemanticsDropped = semantics.SemanticsDropped;

pub const ChromeKind = chrome.ChromeKind;
pub const ChromeRegion = chrome.ChromeRegion;

/// The design vocabulary: roles, tiers, the appearance contract, `Design`
/// and `Tokens`.
///
/// ```zig
/// const look = app.tokens.look(Chip, .container, ui.widgetState(id));
/// ui.open(.{ .id = id, .decoration = look.decoration, .layout = .{ .padding = look.padding, .child_gap = app.tokens.space(.xs) } });
/// ```
pub const design = @import("design.zig");

/// Tweens and springs over `ui.state` that request frames only while they
/// move.
///
/// ```zig
/// const opacity = zui.motion.tween(ui, .of("toast"), f32, if (app.importing) 1 else 0, app.tokens.motion.toast_exit);
/// const drawer_x = zui.motion.spring(ui, .of("drawer"), f32, if (app.drawer_open) 0 else -280, app.tokens.motion.drawer);
/// ```
pub const motion = @import("motion.zig");

pub const Exit = exit.Exit;
pub const ExitFade = exit.ExitFade;

pub const Event = input.Event;
pub const Pointer = input.Pointer;
pub const PointerId = input.PointerId;
pub const PointerKind = input.PointerKind;
pub const PressDevice = input.PressDevice;
pub const PointerButton = input.PointerButton;
pub const PointerMove = input.PointerMove;
pub const Button = input.Button;
pub const Buttons = input.Buttons;
pub const RelativeMotion = input.RelativeMotion;
pub const EventOrigin = input.EventOrigin;
pub const EventOrigins = input.EventOrigins;
pub const Click = input.Click;
pub const Wheel = input.Wheel;
pub const WheelUnit = input.WheelUnit;
pub const WheelPhase = input.WheelPhase;
pub const WheelDevice = input.WheelDevice;
pub const WheelScroll = input.WheelScroll;
pub const Manipulation = input.Manipulation;
pub const NavigationDirection = input.NavigationDirection;
pub const PointerEvents = input.PointerEvents;
pub const Drag = input.Drag;
pub const Key = input.Key;
pub const KeyEvent = input.KeyEvent;
pub const PhysicalKey = input.PhysicalKey;
pub const Modifiers = input.Modifiers;
pub const Chord = input.Chord;
pub const InputSampler = input.InputSampler;
pub const Environment = input.Environment;
pub const EnvironmentChange = input.EnvironmentChange;
pub const ReadingDirection = input.ReadingDirection;
pub const Locale = input.Locale;
pub const HourCycle = input.HourCycle;
pub const Weekday = input.Weekday;
pub const UiFont = input.UiFont;
pub const UiFontChange = input.UiFontChange;
pub const PointerLock = input.PointerLock;
pub const Insets = input.Insets;
pub const Pointing = input.Pointing;
pub const Device = input.Device;
pub const DeviceMode = input.DeviceMode;
pub const Idiom = input.Idiom;
pub const ReducedMotion = input.ReducedMotion;
pub const ViewingDistance = input.ViewingDistance;
pub const Fold = input.Fold;
pub const Monitors = input.Monitors;
pub const ScrollBars = input.ScrollBars;
pub const DataDropped = input.DataDropped;
pub const DataItem = input.DataItem;
pub const DataItems = input.DataItems;
pub const DataKind = input.DataKind;
pub const DataKinds = input.DataKinds;
pub const DragOver = input.DragOver;
pub const OsGesture = input.OsGesture;
pub const Composition = input.Composition;
pub const TextEdit = input.TextEdit;
pub const GamepadId = input.GamepadId;
pub const GamepadEvent = input.GamepadEvent;
pub const GamepadInfo = input.GamepadInfo;
pub const GamepadButton = input.GamepadButton;
pub const GamepadAxis = input.GamepadAxis;
pub const PopupPlaced = input.PopupPlaced;
pub const Lifecycle = input.Lifecycle;
pub const LifecycleSet = input.LifecycleSet;

pub const Id = id.Id;
pub const ids = id.ids;

pub const Axis = style.Axis;
pub const Axes = style.Axes;
pub const Color = style.Color;
pub const ExtendedColor = style.ExtendedColor;
pub const Edges = style.Edges;
pub const CornerRadius = style.CornerRadius;
pub const CornerShape = style.CornerShape;
pub const CornerShapeSet = style.CornerShapeSet;
pub const NestedCorners = style.NestedCorners;
pub const Rect = style.Rect;
pub const Border = style.Border;
pub const BorderWith = style.BorderWith;
pub const Decoration = style.Decoration;
pub const DecorationWith = style.DecorationWith;
pub const ColorRange = style.ColorRange;
pub const ColorRangeWith = style.ColorRangeWith;
pub const Gradient = style.Gradient;
pub const GradientWith = style.GradientWith;
pub const Shadow = style.Shadow;
pub const ShadowWith = style.ShadowWith;
pub const BackdropBlur = style.BackdropBlur;
pub const BackdropBlurWith = style.BackdropBlurWith;
pub const Transform = style.Transform;
pub const Affine = style.Affine;
pub const Effects = style.Effects;
pub const EffectsWith = style.EffectsWith;
pub const Style = style.Style;
pub const StyleWith = style.StyleWith;
pub const Static = style.Static;
pub const static = style.static;
pub const Sizing = style.Sizing;
pub const Sizing2 = style.Sizing2;
pub const TrackWidth = style.TrackWidth;
pub const Direction = style.Direction;
pub const Mirrored = style.Mirrored;
pub const Alignment = style.Alignment;
pub const Alignment2 = style.Alignment2;
pub const Layout = style.Layout;
pub const TextWrap = style.TextWrap;
pub const TextDecoration = style.TextDecoration;
pub const TextDecorationWith = style.TextDecorationWith;
pub const TextDecorationLine = style.TextDecorationLine;
pub const UndecoratedTextStyleWith = style.UndecoratedTextStyleWith;
pub const MeasureKey = style.MeasureKey;
pub const BreakSink = text.BreakSink;
pub const Scroll = style.Scroll;
pub const Floating = style.Floating;
pub const Beside = style.Beside;
pub const Side = style.Side;
pub const Sides = style.Sides;
pub const AttachTo = style.AttachTo;
pub const FloatingClip = style.FloatingClip;
pub const Stack = style.Stack;
pub const AnchorPoint = style.AnchorPoint;

pub const WidgetState = interaction.WidgetState;
pub const ScrollState = interaction.ScrollState;
pub const Gestures = interaction.Gestures;
pub const Momentum = interaction.Momentum;

test {
    std.testing.refAllDecls(@This());
    _ = @import("commands.zig");
    _ = @import("paths.zig");
    _ = @import("text.zig");
    _ = @import("input.zig");
    _ = @import("state.zig");
    _ = @import("parallel_measure.zig");
    _ = @import("sources.zig");
    _ = @import("tests/golden.zig");
    _ = @import("tests/invariants.zig");
    _ = @import("tests/memory.zig");
    _ = @import("tests/interaction.zig");
    _ = @import("tests/hit_size.zig");
    _ = @import("tests/layers.zig");
    _ = @import("tests/frames.zig");
    _ = @import("tests/parallel.zig");
    _ = @import("tests/tracing.zig");
    _ = @import("tests/sources.zig");
    _ = @import("tests/renderers.zig");
    _ = @import("tests/hosts.zig");
    _ = @import("tests/relay.zig");
    _ = @import("tests/styles.zig");
    _ = @import("tests/segmentation.zig");
    _ = @import("tests/mirroring.zig");
    _ = @import("tests/beside.zig");
    _ = @import("tests/wrapping.zig");
    _ = @import("tests/tracks.zig");
    _ = @import("tests/followed_sizes.zig");
    _ = @import("tests/scrolling.zig");
    _ = @import("tests/gestures.zig");
    _ = @import("tests/drag_drop.zig");
    _ = @import("tests/effects.zig");
    _ = @import("tests/materials.zig");
    _ = @import("tests/transforms.zig");
    _ = @import("tests/colors.zig");
    _ = @import("tests/inspection.zig");
    _ = @import("tests/semantics.zig");
    _ = @import("tests/chrome.zig");
    _ = @import("tests/exit_animations.zig");
    _ = @import("tests/motion.zig");
    _ = @import("tests/design.zig");
    _ = @import("tests/corners.zig");
    _ = @import("tests/borders.zig");
    _ = @import("tests/focus_ring.zig");
    _ = @import("tests/snapping.zig");
    _ = @import("tests/paths.zig");
    _ = @import("tests/service_calls.zig");
    _ = @import("tests/flattening.zig");
    _ = @import("stream_ring.zig");
    _ = @import("tests/streams.zig");
}
