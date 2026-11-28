const std = @import("std");

pub const Error = error{Malformed};

/// The ZON a catalog is written in: structs of fields, strings, and line
/// comments, read without allocating.
pub const Reader = struct {
    bytes: []const u8,
    index: usize = 0,

    fn skipSpace(self: *Reader) void {
        const bytes = self.bytes;
        while (self.index < bytes.len) {
            switch (bytes[self.index]) {
                ' ', '\t', '\r', '\n' => self.index += 1,
                '/' => {
                    if (self.index + 1 >= bytes.len or bytes[self.index + 1] != '/') return;
                    self.index = std.mem.indexOfScalarPos(u8, bytes, self.index, '\n') orelse bytes.len;
                },
                else => return,
            }
        }
    }

    pub fn peek(self: *Reader) ?u8 {
        self.skipSpace();
        return if (self.index < self.bytes.len) self.bytes[self.index] else null;
    }

    pub fn take(self: *Reader, byte: u8) bool {
        if (self.peek() != byte) return false;
        self.index += 1;
        return true;
    }

    pub fn expect(self: *Reader, byte: u8) Error!void {
        if (!self.take(byte)) return error.Malformed;
    }

    pub fn startsStruct(self: *Reader) bool {
        self.skipSpace();
        return std.mem.startsWith(u8, self.bytes[self.index..], ".{");
    }

    pub fn beginStruct(self: *Reader) Error!void {
        if (!self.startsStruct()) return error.Malformed;
        self.index += 2;
    }

    /// The next field's name and its `=`, or null at the struct's end.
    /// `first` is whether no field came before it.
    pub fn nextField(self: *Reader, first: bool) Error!?[]const u8 {
        if (self.take('}')) return null;
        if (!first) {
            try self.expect(',');
            if (self.take('}')) return null;
        }
        try self.expect('.');
        const name = try self.identifier();
        try self.expect('=');
        return name;
    }

    fn identifier(self: *Reader) Error![]const u8 {
        const bytes = self.bytes;
        const start = self.index;
        if (std.mem.startsWith(u8, bytes[start..], "@\"")) {
            const end = std.mem.indexOfAnyPos(u8, bytes, start + 2, "\"\\\n") orelse return error.Malformed;
            if (bytes[end] != '"') return error.Malformed;
            self.index = end + 1;
            return bytes[start + 2 .. end];
        }
        var end = start;
        while (end < bytes.len and (std.ascii.isAlphanumeric(bytes[end]) or bytes[end] == '_')) end += 1;
        if (end == start or std.ascii.isDigit(bytes[start])) return error.Malformed;
        self.index = end;
        return bytes[start..end];
    }

    pub fn startsString(self: *Reader) bool {
        const next = self.peek() orelse return false;
        return next == '"' or std.mem.startsWith(u8, self.bytes[self.index..], "\\\\");
    }

    /// Decodes a string literal into `out`, which is never shorter than
    /// what remains to be read, and returns its length.
    pub fn string(self: *Reader, out: []u8) Error!usize {
        self.skipSpace();
        if (std.mem.startsWith(u8, self.bytes[self.index..], "\\\\")) return self.multilineString(out);
        try self.expect('"');
        const bytes = self.bytes;
        var len: usize = 0;
        while (true) {
            if (self.index >= bytes.len) return error.Malformed;
            const byte = bytes[self.index];
            self.index += 1;
            switch (byte) {
                '"' => return len,
                '\n' => return error.Malformed,
                '\\' => len += try self.escape(out[len..]),
                else => {
                    out[len] = byte;
                    len += 1;
                },
            }
        }
    }

    fn escape(self: *Reader, out: []u8) Error!usize {
        const bytes = self.bytes;
        if (self.index >= bytes.len) return error.Malformed;
        const kind = bytes[self.index];
        self.index += 1;
        const simple: ?u8 = switch (kind) {
            'n' => '\n',
            'r' => '\r',
            't' => '\t',
            '\\', '\'', '"' => kind,
            else => null,
        };
        if (simple) |byte| {
            out[0] = byte;
            return 1;
        }
        switch (kind) {
            'x' => {
                if (self.index + 2 > bytes.len) return error.Malformed;
                out[0] = std.fmt.parseInt(u8, bytes[self.index..][0..2], 16) catch return error.Malformed;
                self.index += 2;
                return 1;
            },
            'u' => {
                if (self.index >= bytes.len or bytes[self.index] != '{') return error.Malformed;
                const close = std.mem.indexOfScalarPos(u8, bytes, self.index, '}') orelse return error.Malformed;
                const digits = bytes[self.index + 1 .. close];
                if (digits.len == 0 or digits.len > 6) return error.Malformed;
                const codepoint = std.fmt.parseInt(u21, digits, 16) catch return error.Malformed;
                self.index = close + 1;
                return std.unicode.utf8Encode(codepoint, out[0..4]) catch error.Malformed;
            },
            else => return error.Malformed,
        }
    }

    fn multilineString(self: *Reader, out: []u8) Error!usize {
        const bytes = self.bytes;
        var len: usize = 0;
        var first = true;
        while (true) {
            self.skipHorizontalSpace();
            if (!std.mem.startsWith(u8, bytes[self.index..], "\\\\")) return len;
            if (!first) {
                out[len] = '\n';
                len += 1;
            }
            first = false;
            const start = self.index + 2;
            const end = std.mem.indexOfScalarPos(u8, bytes, start, '\n') orelse bytes.len;
            const line = std.mem.trimEnd(u8, bytes[start..end], "\r");
            @memcpy(out[len..][0..line.len], line);
            len += line.len;
            self.index = @min(end + 1, bytes.len);
        }
    }

    fn skipHorizontalSpace(self: *Reader) void {
        while (self.index < self.bytes.len and (self.bytes[self.index] == ' ' or self.bytes[self.index] == '\t')) self.index += 1;
    }

    /// Whether nothing but space and comments follows.
    pub fn atEnd(self: *Reader) bool {
        return self.peek() == null;
    }
};
