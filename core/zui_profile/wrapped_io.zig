const std = @import("std");
const format = @import("trace_format.zig");

const VTable = std.Io.VTable;
const AnyFuture = std.Io.AnyFuture;
const Alignment = std.mem.Alignment;
const Outcome = format.IoOutcome;

/// What an `Io` wrapped holds: the `Io` it passes each operation on to.
pub const Slot = struct {
    inner: std.Io,
};

/// A `std.Io.VTable` whose every operation `Recorder` records and passes
/// on to the `Io` of the `Slot` its userdata points to.
///
/// `Recorder` declares:
///
/// ```zig
/// fn operationId(comptime field: []const u8) u16
/// fn beginOperation(id: u16) void
/// fn endOperation(id: u16, outcome: format.IoOutcome, bytes: u64) void
/// fn spawn(id: u16) u32                         // the task started, 0 when not recording
/// fn beginTask(task: u32) u32                   // the task the thread ran before it
/// fn endTask(task: u32, previous: u32) void
/// fn rememberPending(future: usize, task: u32) void
/// fn takePending(future: usize) u32             // 0 for a future it does not hold
/// fn beginAwait(id: u16, task: u32, frame_address: usize, return_address: usize) void
/// fn endAwait(id: u16, task: u32) void
/// fn taskUnfollowed() void                      // a task run without its begin and end
/// ```
pub fn Wrapper(comptime Recorder: type) type {
    return struct {
        /// Each field forwards to the slot's `Io`; those that start, await
        /// or batch tasks also record what they start or wait for.
        pub const vtable: VTable = built: {
            var built: VTable = undefined;
            for (std.meta.fields(VTable)) |field| {
                @field(built, field.name) = if (@hasDecl(RecordedTheirOwnWay, field.name)) &@field(RecordedTheirOwnWay, field.name) else &Forwarding(field.name).call;
            }
            break :built built;
        };

        /// Whether `io` is already one of this wrapper's.
        pub fn isWrapped(io: std.Io) bool {
            return io.vtable == &vtable;
        }

        fn innerOf(userdata: ?*anyopaque) std.Io {
            const slot: *const Slot = @ptrCast(@alignCast(userdata));
            return slot.inner;
        }

        fn Function(comptime field: []const u8) type {
            return @typeInfo(@FieldType(VTable, field)).pointer.child;
        }

        fn ReturnOf(comptime field: []const u8) type {
            return @typeInfo(Function(field)).@"fn".return_type.?;
        }

        fn Forwarding(comptime field: []const u8) type {
            const parameters = @typeInfo(Function(field)).@"fn".params;
            const R = ReturnOf(field);
            const P = struct {
                fn of(comptime index: usize) type {
                    return parameters[index].type.?;
                }
            }.of;
            return switch (parameters.len) {
                1 => struct {
                    fn call(userdata: ?*anyopaque) R {
                        return forward(field, userdata, .{});
                    }
                },
                2 => struct {
                    fn call(userdata: ?*anyopaque, a: P(1)) R {
                        return forward(field, userdata, .{a});
                    }
                },
                3 => struct {
                    fn call(userdata: ?*anyopaque, a: P(1), b: P(2)) R {
                        return forward(field, userdata, .{ a, b });
                    }
                },
                4 => struct {
                    fn call(userdata: ?*anyopaque, a: P(1), b: P(2), c: P(3)) R {
                        return forward(field, userdata, .{ a, b, c });
                    }
                },
                5 => struct {
                    fn call(userdata: ?*anyopaque, a: P(1), b: P(2), c: P(3), d: P(4)) R {
                        return forward(field, userdata, .{ a, b, c, d });
                    }
                },
                6 => struct {
                    fn call(userdata: ?*anyopaque, a: P(1), b: P(2), c: P(3), d: P(4), e: P(5)) R {
                        return forward(field, userdata, .{ a, b, c, d, e });
                    }
                },
                7 => struct {
                    fn call(userdata: ?*anyopaque, a: P(1), b: P(2), c: P(3), d: P(4), e: P(5), f: P(6)) R {
                        return forward(field, userdata, .{ a, b, c, d, e, f });
                    }
                },
                8 => struct {
                    fn call(userdata: ?*anyopaque, a: P(1), b: P(2), c: P(3), d: P(4), e: P(5), f: P(6), g: P(7)) R {
                        return forward(field, userdata, .{ a, b, c, d, e, f, g });
                    }
                },
                else => @compileError("zui_profile: std.Io.VTable." ++ field ++ " takes more parameters than Io(inner) forwards"),
            };
        }

        inline fn forward(comptime field: []const u8, userdata: ?*anyopaque, arguments: anytype) ReturnOf(field) {
            const inner = innerOf(userdata);
            const id = comptime Recorder.operationId(field);
            Recorder.beginOperation(id);
            const result = @call(.auto, @field(inner.vtable, field), .{inner.userdata} ++ arguments);
            Recorder.endOperation(id, outcomeOf(result), bytesOf(field, result));
            return result;
        }

        fn outcomeOf(result: anytype) Outcome {
            const Result = @TypeOf(result);
            return switch (@typeInfo(Result)) {
                .error_union => if (result) |_| .done else |err| outcomeOfError(err),
                .error_set => outcomeOfError(result),
                .@"struct" => |info| if (info.is_tuple and info.fields.len == 2 and @typeInfo(info.fields[0].type) == .optional)
                    (if (result[0]) |err| outcomeOfError(err) else .done)
                else
                    .done,
                else => .done,
            };
        }

        fn outcomeOfError(err: anyerror) Outcome {
            return if (err == error.Canceled) .canceled else .failed;
        }

        /// The bytes an operation that reads or writes moved; 0 for the rest.
        fn bytesOf(comptime field: []const u8, result: anytype) u64 {
            if (comptime std.mem.eql(u8, field, "dirRead")) return 0;
            const Result = @TypeOf(result);
            return switch (@typeInfo(Result)) {
                .error_union => |info| if (info.payload == usize) (result catch 0) else 0,
                .@"struct" => |info| if (info.is_tuple and info.fields.len == 2 and info.fields[1].type == usize) result[1] else 0,
                else => 0,
            };
        }

        const size_classes = [_]usize{ 1 << 6, 1 << 8, 1 << 10, 1 << 12, 1 << 14, 1 << 16, 1 << 18, 1 << 20 };
        const most_context_alignment: Alignment = .@"64";

        /// A task's context as the inner `Io` copies it: this header, then
        /// the task's own context at `context_offset`.
        fn Followed(comptime Start: type) type {
            return struct {
                start: Start,
                task: u32,
                context_offset: u32,

                const Header = @This();

                fn contextOf(header: *const Header) *const anyopaque {
                    return @ptrFromInt(@intFromPtr(header) + header.context_offset);
                }

                /// Calls `spawner.spawn` with a context whose start records
                /// the task's begin and end, or with the task's own when it
                /// cannot be copied behind a header.
                fn spawn(task: u32, start: Start, context: []const u8, context_alignment: Alignment, trampoline: Start, spawner: anytype) @TypeOf(spawner).Result {
                    if (context_alignment.compare(.lte, most_context_alignment)) {
                        const alignment = context_alignment.max(.of(Header));
                        const offset = context_alignment.forward(@sizeOf(Header));
                        const needed = offset + context.len;
                        inline for (size_classes) |capacity| {
                            if (needed <= capacity) return spawnWithin(capacity, .{ .start = start, .task = task, .context_offset = @intCast(offset) }, context, alignment, trampoline, spawner);
                        }
                    }
                    Recorder.taskUnfollowed();
                    return spawner.spawn(context, context_alignment, start);
                }

                noinline fn spawnWithin(comptime capacity: usize, header: Header, context: []const u8, alignment: Alignment, trampoline: Start, spawner: anytype) @TypeOf(spawner).Result {
                    var buffer: [capacity]u8 align(comptime most_context_alignment.toByteUnits()) = undefined;
                    @memcpy(buffer[0..@sizeOf(Header)], std.mem.asBytes(&header));
                    @memcpy(buffer[header.context_offset..][0..context.len], context);
                    return spawner.spawn(buffer[0 .. header.context_offset + context.len], alignment, trampoline);
                }
            };
        }

        const FutureStart = *const fn (context: *const anyopaque, result: *anyopaque) void;
        const GroupStart = *const fn (context: *const anyopaque) void;
        const FollowedFuture = Followed(FutureStart);
        const FollowedGroupTask = Followed(GroupStart);

        fn startFollowedFuture(context: *const anyopaque, result: *anyopaque) void {
            const header: *const FollowedFuture = @ptrCast(@alignCast(context));
            const previous = Recorder.beginTask(header.task);
            defer Recorder.endTask(header.task, previous);
            header.start(header.contextOf(), result);
        }

        fn startFollowedGroupTask(context: *const anyopaque) void {
            const header: *const FollowedGroupTask = @ptrCast(@alignCast(context));
            const previous = Recorder.beginTask(header.task);
            defer Recorder.endTask(header.task, previous);
            header.start(header.contextOf());
        }

        const RecordedTheirOwnWay = struct {
            fn crashHandler(userdata: ?*anyopaque) void {
                const inner = innerOf(userdata);
                inner.vtable.crashHandler(inner.userdata);
            }

            fn async(userdata: ?*anyopaque, result: []u8, result_alignment: Alignment, context: []const u8, context_alignment: Alignment, start: FutureStart) ?*AnyFuture {
                const inner = innerOf(userdata);
                const Spawner = struct {
                    inner: std.Io,
                    result: []u8,
                    result_alignment: Alignment,

                    const Result = ?*AnyFuture;

                    fn spawn(spawner: @This(), spawned_context: []const u8, spawned_alignment: Alignment, spawned_start: FutureStart) Result {
                        return spawner.inner.vtable.async(spawner.inner.userdata, spawner.result, spawner.result_alignment, spawned_context, spawned_alignment, spawned_start);
                    }
                };
                const spawner: Spawner = .{ .inner = inner, .result = result, .result_alignment = result_alignment };
                const task = Recorder.spawn(comptime Recorder.operationId("async"));
                if (task == 0) return spawner.spawn(context, context_alignment, start);
                const future = FollowedFuture.spawn(task, start, context, context_alignment, startFollowedFuture, spawner) orelse return null;
                Recorder.rememberPending(@intFromPtr(future), task);
                return future;
            }

            fn concurrent(userdata: ?*anyopaque, result_len: usize, result_alignment: Alignment, context: []const u8, context_alignment: Alignment, start: FutureStart) std.Io.ConcurrentError!*AnyFuture {
                const inner = innerOf(userdata);
                const Spawner = struct {
                    inner: std.Io,
                    result_len: usize,
                    result_alignment: Alignment,

                    const Result = std.Io.ConcurrentError!*AnyFuture;

                    fn spawn(spawner: @This(), spawned_context: []const u8, spawned_alignment: Alignment, spawned_start: FutureStart) Result {
                        return spawner.inner.vtable.concurrent(spawner.inner.userdata, spawner.result_len, spawner.result_alignment, spawned_context, spawned_alignment, spawned_start);
                    }
                };
                const spawner: Spawner = .{ .inner = inner, .result_len = result_len, .result_alignment = result_alignment };
                const task = Recorder.spawn(comptime Recorder.operationId("concurrent"));
                if (task == 0) return spawner.spawn(context, context_alignment, start);
                const future = try FollowedFuture.spawn(task, start, context, context_alignment, startFollowedFuture, spawner);
                Recorder.rememberPending(@intFromPtr(future), task);
                return future;
            }

            fn await(userdata: ?*anyopaque, any_future: *AnyFuture, result: []u8, result_alignment: Alignment) void {
                const inner = innerOf(userdata);
                const id = comptime Recorder.operationId("await");
                const task = Recorder.takePending(@intFromPtr(any_future));
                Recorder.beginAwait(id, task, @frameAddress(), @returnAddress());
                inner.vtable.await(inner.userdata, any_future, result, result_alignment);
                Recorder.endAwait(id, task);
            }

            fn cancel(userdata: ?*anyopaque, any_future: *AnyFuture, result: []u8, result_alignment: Alignment) void {
                const inner = innerOf(userdata);
                const id = comptime Recorder.operationId("cancel");
                const task = Recorder.takePending(@intFromPtr(any_future));
                Recorder.beginAwait(id, task, @frameAddress(), @returnAddress());
                inner.vtable.cancel(inner.userdata, any_future, result, result_alignment);
                Recorder.endAwait(id, task);
            }

            fn groupAsync(userdata: ?*anyopaque, group: *std.Io.Group, context: []const u8, context_alignment: Alignment, start: GroupStart) void {
                const inner = innerOf(userdata);
                const Spawner = struct {
                    inner: std.Io,
                    group: *std.Io.Group,

                    const Result = void;

                    fn spawn(spawner: @This(), spawned_context: []const u8, spawned_alignment: Alignment, spawned_start: GroupStart) Result {
                        spawner.inner.vtable.groupAsync(spawner.inner.userdata, spawner.group, spawned_context, spawned_alignment, spawned_start);
                    }
                };
                const spawner: Spawner = .{ .inner = inner, .group = group };
                const task = Recorder.spawn(comptime Recorder.operationId("groupAsync"));
                if (task == 0) return spawner.spawn(context, context_alignment, start);
                FollowedGroupTask.spawn(task, start, context, context_alignment, startFollowedGroupTask, spawner);
            }

            fn groupConcurrent(userdata: ?*anyopaque, group: *std.Io.Group, context: []const u8, context_alignment: Alignment, start: GroupStart) std.Io.ConcurrentError!void {
                const inner = innerOf(userdata);
                const Spawner = struct {
                    inner: std.Io,
                    group: *std.Io.Group,

                    const Result = std.Io.ConcurrentError!void;

                    fn spawn(spawner: @This(), spawned_context: []const u8, spawned_alignment: Alignment, spawned_start: GroupStart) Result {
                        return spawner.inner.vtable.groupConcurrent(spawner.inner.userdata, spawner.group, spawned_context, spawned_alignment, spawned_start);
                    }
                };
                const spawner: Spawner = .{ .inner = inner, .group = group };
                const task = Recorder.spawn(comptime Recorder.operationId("groupConcurrent"));
                if (task == 0) return spawner.spawn(context, context_alignment, start);
                return FollowedGroupTask.spawn(task, start, context, context_alignment, startFollowedGroupTask, spawner);
            }

            fn groupAwait(userdata: ?*anyopaque, group: *std.Io.Group, token: *anyopaque) std.Io.Cancelable!void {
                const inner = innerOf(userdata);
                const id = comptime Recorder.operationId("groupAwait");
                Recorder.beginAwait(id, 0, @frameAddress(), @returnAddress());
                defer Recorder.endAwait(id, 0);
                return inner.vtable.groupAwait(inner.userdata, group, token);
            }

            fn groupCancel(userdata: ?*anyopaque, group: *std.Io.Group, token: *anyopaque) void {
                const inner = innerOf(userdata);
                const id = comptime Recorder.operationId("groupCancel");
                Recorder.beginAwait(id, 0, @frameAddress(), @returnAddress());
                defer Recorder.endAwait(id, 0);
                inner.vtable.groupCancel(inner.userdata, group, token);
            }

            fn operate(userdata: ?*anyopaque, operation: std.Io.Operation) std.Io.Cancelable!std.Io.Operation.Result {
                const inner = innerOf(userdata);
                const id = comptime Recorder.operationId("operate");
                Recorder.beginOperation(id);
                const result = inner.vtable.operate(inner.userdata, operation);
                var outcome: Outcome = .done;
                var bytes: u64 = 0;
                if (result) |operated| {
                    switch (operation) {
                        inline else => |_, tag| {
                            const Operated = @FieldType(std.Io.Operation.Result, @tagName(tag));
                            if (Operated == noreturn) unreachable;
                            const value = @field(operated, @tagName(tag));
                            outcome = outcomeOf(value);
                            bytes = bytesOf(@tagName(tag), value);
                        },
                    }
                } else |err| outcome = outcomeOfError(err);
                Recorder.endOperation(id, outcome, bytes);
                return result;
            }
        };
    };
}
