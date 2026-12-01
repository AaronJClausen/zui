//! What an application's users bring an agent of their own through, or
//! use the application's own actions done by a model with. So far it
//! holds the model contract: the conversation a model reads, the pieces it
//! answers in, the source they arrive through, the check of each tool
//! call, a model that answers from a recording, and the contract's suite;
//! and the journal, which takes the application's domains around a run
//! and undoes the run whole or takes back a piece of it.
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
const journal = @import("journal.zig");
const snapshot = @import("snapshot.zig");
const plain_data = @import("plain_data.zig");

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

pub const Journal = journal.Journal;
pub const JournalConfig = journal.JournalConfig;
pub const JournalDiagnostics = journal.JournalDiagnostics;
pub const RunStart = journal.RunStart;
pub const Outcome = journal.Outcome;
pub const Step = journal.Step;
pub const StepEffect = journal.StepEffect;
pub const RecordedStep = journal.RecordedStep;
pub const Compensation = journal.Compensation;
pub const Compensator = journal.Compensator;
pub const Change = journal.Change;
pub const ChangeIterator = journal.ChangeIterator;
pub const OpenError = journal.OpenError;
pub const TakeBackError = journal.TakeBackError;
pub const needsConfirmation = journal.needsConfirmation;
pub const person_agent_id = journal.person_agent_id;
pub const max_text_bytes = journal.max_text_bytes;
pub const max_conflicts_listed = journal.max_conflicts_listed;

pub const SnapshotWriter = snapshot.SnapshotWriter;
pub const SnapshotReader = snapshot.SnapshotReader;
pub const SnapshotError = snapshot.SnapshotError;
pub const RestoreError = snapshot.RestoreError;
pub const DomainOptions = snapshot.DomainOptions;
pub const RestoreReport = snapshot.RestoreReport;
pub const max_report_entries = plain_data.max_report_entries;

/// Fails to compile, with the journal contract's message, unless
/// `App.zuiJournal` returns a struct of pointers to domains the journal
/// can take: plain data, or a type with its own `zuiSnapshot` and
/// `zuiRestore`.
pub fn checkJournal(comptime App: type) void {
    snapshot.checkJournal(App);
}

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
