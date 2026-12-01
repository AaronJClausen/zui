//! What an application's users bring an agent of their own through, or
//! use the application's own actions done by a model with. So far it
//! holds the model contract: the conversation a model reads, the pieces it
//! answers in, the source they arrive through, the check of each tool
//! call, a model that answers from a recording, and the contract's suite.
//!
//! ```zig
//! const HarbourModel = struct {
//!     pub fn zuiTurn(self: *HarbourModel, io: std.Io, conversation: *const zui_assist.Conversation, answer: zui_assist.AnswerSink) zui_assist.TurnError!void { ... }
//!     pub fn zuiCancel(self: *HarbourModel, turn: zui_assist.TurnId) void { ... }
//! };
//! comptime zui_assist.checkModel(HarbourModel);
//! ```

const zui = @import("zui");
const model = @import("model.zig");
const answers = @import("answers.zig");
const tool_call_check = @import("tool_call_check.zig");
const recording_model = @import("recording_model.zig");
const capacity = @import("capacity.zig");

pub const TurnId = model.TurnId;
pub const Conversation = model.Conversation;
pub const Message = model.Message;
pub const Tool = model.Tool;
pub const ToolCall = model.ToolCall;
pub const Piece = model.Piece;
pub const TurnError = model.TurnError;
pub const AnswerSink = model.AnswerSink;

pub const Answers = answers.Answers;
pub const PieceIterator = answers.PieceIterator;

pub const ToolCallChecker = tool_call_check.ToolCallChecker;
pub const ToolCallVerdict = tool_call_check.ToolCallVerdict;
pub const ToolCallRefusal = tool_call_check.ToolCallRefusal;
pub const max_schema_depth = tool_call_check.max_schema_depth;

pub const ModelLimits = capacity.ModelLimits;
pub const DraftBudget = capacity.DraftBudget;

pub const RecordingModel = recording_model.RecordingModel;

/// The model contract's conformance suite, `expectModelConforms`.
pub const testing = @import("testing.zig");

/// `zui.checkModel` with this vocabulary: fails to compile, naming the
/// declaration, unless `Model` implements the model contract.
pub fn checkModel(comptime Model: type) void {
    zui.checkModel(Model, @This());
}

test {
    _ = @import("tests.zig");
}
