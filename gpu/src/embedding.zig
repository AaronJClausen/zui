const std = @import("std");
const contract = @import("contract.zig");

/// A content stream's textures, which a producer on another thread or in
/// another process draws into in turn, signalling the ring's fence as each
/// is finished, so the renderer samples the newest finished one and never
/// waits for the producer.
///
/// ```zig
/// var ring: zui_gpu.TextureRing(3) = .init(textures, fence);
/// const frame = ring.acquire(); // the producer draws into frame.texture, signalling frame.signal
/// const shown = ring.newestFinished(backend.zuiFenceCompleted(ring.fence)); // the renderer samples it
/// ```
pub fn TextureRing(comptime length: u8) type {
    if (length < 2) @compileError("zui_gpu: a TextureRing holds at least 2 textures, so one is shown while the next is drawn");
    return struct {
        const Ring = @This();

        textures: [length]contract.Texture,
        fence: contract.Fence,
        /// The fence's value that marks each texture finished; 0 for one
        /// never drawn.
        finished_at: [length]u64 = @splat(0),
        next: u8 = 0,
        next_value: u64 = 1,

        pub fn init(textures: [length]contract.Texture, fence: contract.Fence) Ring {
            return .{ .textures = textures, .fence = fence };
        }

        pub const Acquired = struct {
            texture: contract.Texture,
            /// What the producer's last pass into it signals.
            signal: contract.FenceValue,
        };

        /// The texture the producer draws into next, the oldest.
        pub fn acquire(ring: *Ring) Acquired {
            const index = ring.next;
            const value = ring.next_value;
            ring.finished_at[index] = value;
            ring.next = (index + 1) % length;
            ring.next_value += 1;
            return .{ .texture = ring.textures[index], .signal = .{ .fence = ring.fence, .value = value } };
        }

        /// The newest texture whose fence value `completed`, the fence's
        /// highest reached, has passed; null while none has finished.
        pub fn newestFinished(ring: *const Ring, completed: u64) ?contract.Texture {
            var newest: ?usize = null;
            for (ring.finished_at, 0..) |value, index| {
                if (value == 0 or value > completed) continue;
                if (newest == null or value > ring.finished_at[newest.?]) newest = index;
            }
            return if (newest) |index| ring.textures[index] else null;
        }
    };
}
