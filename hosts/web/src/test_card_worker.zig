const session_worker = @import("session_worker.zig");
const test_card_session = @import("test_card_session.zig");
const worker = session_worker.SessionWorker(test_card_session.TestCardSession);

pub const std_options = session_worker.std_options;

export fn zuiTestCardSceneCount() u32 {
    return test_card_session.Scene.count;
}

export fn zuiTestCardNewestSceneName() [*:0]const u8 {
    return @tagName(test_card_session.newestScene(&worker.session));
}
