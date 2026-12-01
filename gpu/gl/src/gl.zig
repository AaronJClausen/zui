//! The entry points the backend calls, each found through
//! `eglGetProcAddress` when it starts, and the enumerants it passes them:
//! only those OpenGL 3.3 core and OpenGL ES 3.0 both have.

const std = @import("std");

pub const Enum = u32;
pub const Uint = u32;
pub const Int = i32;
pub const Sizei = i32;
pub const Boolean = u8;
pub const Bitfield = u32;
pub const Float = f32;
pub const Intptr = isize;
pub const Sizeiptr = isize;
pub const Sync = *opaque {};

pub const NO_ERROR = 0;
pub const INVALID_ENUM = 0x0500;
pub const INVALID_VALUE = 0x0501;
pub const INVALID_OPERATION = 0x0502;
pub const OUT_OF_MEMORY = 0x0505;
pub const INVALID_FRAMEBUFFER_OPERATION = 0x0506;
pub const CONTEXT_LOST = 0x0507;

pub const RENDERER = 0x1F01;
pub const EXTENSIONS = 0x1F03;
pub const NUM_EXTENSIONS = 0x821D;
pub const MAX_TEXTURE_SIZE = 0x0D33;
pub const MAJOR_VERSION = 0x821B;
pub const MINOR_VERSION = 0x821C;
pub const UNIFORM_BUFFER_OFFSET_ALIGNMENT = 0x8A34;
pub const MAX_UNIFORM_BLOCK_SIZE = 0x8A30;

pub const TEXTURE_2D = 0x0DE1;
pub const TEXTURE0 = 0x84C0;
pub const TEXTURE_MIN_FILTER = 0x2801;
pub const TEXTURE_MAG_FILTER = 0x2800;
pub const TEXTURE_WRAP_S = 0x2802;
pub const TEXTURE_WRAP_T = 0x2803;
pub const TEXTURE_BASE_LEVEL = 0x813C;
pub const TEXTURE_MAX_LEVEL = 0x813D;
pub const LINEAR = 0x2601;
pub const NEAREST = 0x2600;
pub const CLAMP_TO_EDGE = 0x812F;
pub const UNPACK_ALIGNMENT = 0x0CF5;
pub const PACK_ALIGNMENT = 0x0D05;

pub const RGBA8 = 0x8058;
pub const RG8 = 0x822B;
pub const RGBA16F = 0x881A;
pub const RGBA32F = 0x8814;
pub const RGBA = 0x1908;
pub const RG = 0x8227;
pub const UNSIGNED_BYTE = 0x1401;
pub const UNSIGNED_SHORT = 0x1403;
pub const FLOAT = 0x1406;
pub const HALF_FLOAT = 0x140B;

pub const FRAMEBUFFER = 0x8D40;
pub const READ_FRAMEBUFFER = 0x8CA8;
pub const DRAW_FRAMEBUFFER = 0x8CA9;
pub const COLOR_ATTACHMENT0 = 0x8CE0;
pub const BACK = 0x0405;
pub const BACK_LEFT = 0x0402;
pub const IMPLEMENTATION_COLOR_READ_TYPE = 0x8B9A;
pub const IMPLEMENTATION_COLOR_READ_FORMAT = 0x8B9B;
pub const FRAMEBUFFER_COMPLETE = 0x8CD5;
pub const COLOR_BUFFER_BIT = 0x4000;

pub const ARRAY_BUFFER = 0x8892;
pub const UNIFORM_BUFFER = 0x8A11;
pub const DYNAMIC_DRAW = 0x88E8;

pub const VERTEX_SHADER = 0x8B31;
pub const FRAGMENT_SHADER = 0x8B30;
pub const COMPILE_STATUS = 0x8B81;
pub const LINK_STATUS = 0x8B82;
pub const INVALID_INDEX = 0xFFFFFFFF;

pub const BLEND = 0x0BE2;
pub const DITHER = 0x0BD0;
pub const SCISSOR_TEST = 0x0C11;
pub const ZERO = 0;
pub const ONE = 1;
pub const ONE_MINUS_SRC_ALPHA = 0x0303;
pub const TRIANGLE_STRIP = 0x0005;

pub const SYNC_GPU_COMMANDS_COMPLETE = 0x9117;
pub const SYNC_FLUSH_COMMANDS_BIT = 0x00000001;
pub const ALREADY_SIGNALED = 0x911A;
pub const CONDITION_SATISFIED = 0x911C;

/// Each field is the entry point of its name.
pub const Functions = struct {
    glGetError: *const fn () callconv(.c) Enum,
    glGetString: *const fn (name: Enum) callconv(.c) ?[*:0]const u8,
    glGetStringi: *const fn (name: Enum, index: Uint) callconv(.c) ?[*:0]const u8,
    glGetIntegerv: *const fn (name: Enum, data: *Int) callconv(.c) void,
    glEnable: *const fn (capability: Enum) callconv(.c) void,
    glDisable: *const fn (capability: Enum) callconv(.c) void,
    glFlush: *const fn () callconv(.c) void,
    glPixelStorei: *const fn (name: Enum, value: Int) callconv(.c) void,

    glGenTextures: *const fn (count: Sizei, textures: [*]Uint) callconv(.c) void,
    glDeleteTextures: *const fn (count: Sizei, textures: [*]const Uint) callconv(.c) void,
    glBindTexture: *const fn (target: Enum, texture: Uint) callconv(.c) void,
    glActiveTexture: *const fn (unit: Enum) callconv(.c) void,
    glTexParameteri: *const fn (target: Enum, name: Enum, value: Int) callconv(.c) void,
    glTexImage2D: *const fn (target: Enum, level: Int, internal_format: Int, width: Sizei, height: Sizei, border: Int, format: Enum, kind: Enum, pixels: ?*const anyopaque) callconv(.c) void,
    glTexSubImage2D: *const fn (target: Enum, level: Int, x: Int, y: Int, width: Sizei, height: Sizei, format: Enum, kind: Enum, pixels: ?*const anyopaque) callconv(.c) void,

    glGenFramebuffers: *const fn (count: Sizei, framebuffers: [*]Uint) callconv(.c) void,
    glDeleteFramebuffers: *const fn (count: Sizei, framebuffers: [*]const Uint) callconv(.c) void,
    glBindFramebuffer: *const fn (target: Enum, framebuffer: Uint) callconv(.c) void,
    glFramebufferTexture2D: *const fn (target: Enum, attachment: Enum, texture_target: Enum, texture: Uint, level: Int) callconv(.c) void,
    glCheckFramebufferStatus: *const fn (target: Enum) callconv(.c) Enum,
    glReadBuffer: *const fn (source: Enum) callconv(.c) void,
    glDrawBuffers: *const fn (count: Sizei, buffers: [*]const Enum) callconv(.c) void,
    glReadPixels: *const fn (x: Int, y: Int, width: Sizei, height: Sizei, format: Enum, kind: Enum, pixels: ?*anyopaque) callconv(.c) void,
    glViewport: *const fn (x: Int, y: Int, width: Sizei, height: Sizei) callconv(.c) void,
    glScissor: *const fn (x: Int, y: Int, width: Sizei, height: Sizei) callconv(.c) void,
    glClearColor: *const fn (red: Float, green: Float, blue: Float, alpha: Float) callconv(.c) void,
    glClear: *const fn (mask: Bitfield) callconv(.c) void,
    glBlendFuncSeparate: *const fn (source_color: Enum, target_color: Enum, source_alpha: Enum, target_alpha: Enum) callconv(.c) void,

    glGenBuffers: *const fn (count: Sizei, buffers: [*]Uint) callconv(.c) void,
    glDeleteBuffers: *const fn (count: Sizei, buffers: [*]const Uint) callconv(.c) void,
    glBindBuffer: *const fn (target: Enum, buffer: Uint) callconv(.c) void,
    glBufferData: *const fn (target: Enum, size: Sizeiptr, data: ?*const anyopaque, usage: Enum) callconv(.c) void,
    glBufferSubData: *const fn (target: Enum, offset: Intptr, size: Sizeiptr, data: ?*const anyopaque) callconv(.c) void,
    glBindBufferRange: *const fn (target: Enum, index: Uint, buffer: Uint, offset: Intptr, size: Sizeiptr) callconv(.c) void,

    glCreateShader: *const fn (kind: Enum) callconv(.c) Uint,
    glDeleteShader: *const fn (shader: Uint) callconv(.c) void,
    glShaderSource: *const fn (shader: Uint, count: Sizei, strings: [*]const [*]const u8, lengths: ?[*]const Int) callconv(.c) void,
    glCompileShader: *const fn (shader: Uint) callconv(.c) void,
    glGetShaderiv: *const fn (shader: Uint, name: Enum, value: *Int) callconv(.c) void,
    glGetShaderInfoLog: *const fn (shader: Uint, capacity: Sizei, length: ?*Sizei, log: [*]u8) callconv(.c) void,
    glCreateProgram: *const fn () callconv(.c) Uint,
    glDeleteProgram: *const fn (program: Uint) callconv(.c) void,
    glAttachShader: *const fn (program: Uint, shader: Uint) callconv(.c) void,
    glDetachShader: *const fn (program: Uint, shader: Uint) callconv(.c) void,
    glLinkProgram: *const fn (program: Uint) callconv(.c) void,
    glGetProgramiv: *const fn (program: Uint, name: Enum, value: *Int) callconv(.c) void,
    glGetProgramInfoLog: *const fn (program: Uint, capacity: Sizei, length: ?*Sizei, log: [*]u8) callconv(.c) void,
    glUseProgram: *const fn (program: Uint) callconv(.c) void,
    glGetUniformLocation: *const fn (program: Uint, name: [*:0]const u8) callconv(.c) Int,
    glUniform1i: *const fn (location: Int, value: Int) callconv(.c) void,
    glGetUniformBlockIndex: *const fn (program: Uint, name: [*:0]const u8) callconv(.c) Uint,
    glUniformBlockBinding: *const fn (program: Uint, block: Uint, binding: Uint) callconv(.c) void,

    glGenVertexArrays: *const fn (count: Sizei, arrays: [*]Uint) callconv(.c) void,
    glDeleteVertexArrays: *const fn (count: Sizei, arrays: [*]const Uint) callconv(.c) void,
    glBindVertexArray: *const fn (array: Uint) callconv(.c) void,
    glVertexAttribPointer: *const fn (index: Uint, size: Int, kind: Enum, normalized: Boolean, stride: Sizei, offset: ?*const anyopaque) callconv(.c) void,
    glVertexAttribIPointer: *const fn (index: Uint, size: Int, kind: Enum, stride: Sizei, offset: ?*const anyopaque) callconv(.c) void,
    glVertexAttribDivisor: *const fn (index: Uint, divisor: Uint) callconv(.c) void,
    glEnableVertexAttribArray: *const fn (index: Uint) callconv(.c) void,
    glDisableVertexAttribArray: *const fn (index: Uint) callconv(.c) void,
    glDrawArraysInstanced: *const fn (mode: Enum, first: Int, count: Sizei, instance_count: Sizei) callconv(.c) void,

    glFenceSync: *const fn (condition: Enum, flags: Bitfield) callconv(.c) ?Sync,
    glClientWaitSync: *const fn (sync: Sync, flags: Bitfield, timeout_nanoseconds: u64) callconv(.c) Enum,
    glDeleteSync: *const fn (sync: Sync) callconv(.c) void,

    /// Every entry point from `procAddress`, or the name of the first it
    /// does not find.
    pub fn load(procAddress: anytype) union(enum) { loaded: Functions, missing: [:0]const u8 } {
        var functions: Functions = undefined;
        inline for (@typeInfo(Functions).@"struct".fields) |field| {
            const address = procAddress.find(field.name) orelse return .{ .missing = field.name };
            @field(functions, field.name) = @ptrCast(@alignCast(address));
        }
        return .{ .loaded = functions };
    }
};

/// A GL error's name, for a message.
pub fn errorName(code: Enum) []const u8 {
    return switch (code) {
        INVALID_ENUM => "GL_INVALID_ENUM",
        INVALID_VALUE => "GL_INVALID_VALUE",
        INVALID_OPERATION => "GL_INVALID_OPERATION",
        OUT_OF_MEMORY => "GL_OUT_OF_MEMORY",
        INVALID_FRAMEBUFFER_OPERATION => "GL_INVALID_FRAMEBUFFER_OPERATION",
        CONTEXT_LOST => "GL_CONTEXT_LOST",
        else => "an unknown GL error",
    };
}

test "every entry point is a C function pointer" {
    inline for (@typeInfo(Functions).@"struct".fields) |field| {
        const function = @typeInfo(@typeInfo(field.type).pointer.child).@"fn";
        try std.testing.expect(function.calling_convention.eql(std.builtin.CallingConvention.c));
    }
}
