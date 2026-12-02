/// A run of `profile/tests/injected.zig` with a blocking read on the UI
/// thread every tenth frame, thirty frames long, and its `report.json` as
/// `zui-profile report` wrote it, the paths in it made relative to the
/// repository.
pub const trace = @embedFile("fixture.trace");
pub const report = @embedFile("fixture.report.json");
