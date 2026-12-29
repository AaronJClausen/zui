const session_worker = @import("session_worker.zig");
const worker = session_worker.SessionWorker(@import("tour_session.zig").TourSession);

pub const std_options = session_worker.std_options;
pub const os = session_worker.os;

extern "env" fn performanceNow() f64;

export fn zuiTourTimeFramesOnClock() void {
    worker.session.session.app.stopwatch = .{ .clock = performanceNow };
}

export fn zuiTourNewestFrameMicroseconds() f64 {
    return worker.session.session.app.tour.perf.latest().totalMicroseconds();
}
