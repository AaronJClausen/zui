const std = @import("std");
const builtin = @import("builtin");
const format = @import("zui_profile").format;

/// Where an address is in the source.
pub const Location = struct {
    function: []const u8,
    file: ?[]const u8 = null,
    line: ?u32 = null,

    pub const unknown: Location = .{ .function = "?" };

    pub fn eql(a: Location, b: Location) bool {
        return std.mem.eql(u8, a.function, b.function) and std.mem.eql(u8, a.file orelse "", b.file orelse "") and a.line == b.line;
    }

    pub fn isUnknown(location: Location) bool {
        return std.mem.eql(u8, location.function, "?");
    }
};

/// Debug information is read from DWARF beside an ELF; Windows' PDB is not
/// read yet.
pub const supported = builtin.object_format == .elf;

/// A module whose symbols could not be read, and why.
pub const Problem = struct {
    path: []const u8,
    reason: []const u8,
};

/// Maps the addresses a trace records to functions and lines, through the
/// debug information of each module `MODS` names, read after the run.
pub const Symbolizer = struct {
    arena: std.mem.Allocator,
    io: std.Io,
    modules: []const format.Module,
    states: []State,
    working_directory: []const u8,
    cache: std.AutoHashMapUnmanaged(u64, Location) = .empty,
    holders: std.AutoHashMapUnmanaged(u64, Location) = .empty,

    const State = union(enum) {
        unread,
        read: *Loaded,
        refused: []const u8,
    };

    pub fn init(arena: std.mem.Allocator, io: std.Io, modules: []const format.Module) !Symbolizer {
        const states = try arena.alloc(State, modules.len);
        @memset(states, .unread);
        var working_directory_buffer: [std.fs.max_path_bytes]u8 = undefined;
        const working_directory = if (std.Io.Dir.cwd().realPath(io, &working_directory_buffer)) |length| try arena.dupe(u8, working_directory_buffer[0..length]) else |_| "";
        return .{ .arena = arena, .io = io, .modules = modules, .states = states, .working_directory = working_directory };
    }

    /// The source of the instruction at `address`, as a sampled instruction
    /// gives it.
    pub fn locateInstruction(symbolizer: *Symbolizer, address: u64) Location {
        if (symbolizer.cache.get(address)) |found| return found;
        const found = symbolizer.resolve(address) orelse Location.unknown;
        symbolizer.cache.put(symbolizer.arena, address, found) catch {};
        return found;
    }

    /// The source of the call a return address returns from.
    pub fn locateReturn(symbolizer: *Symbolizer, return_address: u64) Location {
        return symbolizer.locateInstruction(return_address -| 1);
    }

    /// The function an instruction was compiled into, at its own last line
    /// before the instruction, when the instruction's innermost source is
    /// another function inlined into it; null when nothing was inlined
    /// there.
    pub fn locateHolder(symbolizer: *Symbolizer, address: u64) ?Location {
        if (symbolizer.holders.get(address)) |found| return found;
        const index = symbolizer.moduleIndexOf(address) orelse return null;
        const loaded = symbolizer.load(index) orelse return null;
        var location = loaded.locateHolder(address -% loaded.bias) orelse return null;
        if (location.file) |path| location.file = symbolizer.relative(path);
        symbolizer.holders.put(symbolizer.arena, address, location) catch {};
        return location;
    }

    /// The global variable whose bytes hold `address`, from the symbol
    /// table of the module it falls in.
    pub fn globalAt(symbolizer: *Symbolizer, address: u64) ?[]const u8 {
        const index = symbolizer.moduleIndexOf(address) orelse return null;
        const loaded = symbolizer.load(index) orelse return null;
        return loaded.objectAt(address -% loaded.bias);
    }

    /// Whether the executable itself had debug information.
    pub fn executableHasDebugInformation(symbolizer: *Symbolizer, executable_path: []const u8) bool {
        for (symbolizer.modules, 0..) |module, index| {
            if (!std.mem.eql(u8, module.path, executable_path)) continue;
            const loaded = symbolizer.load(index) orelse return false;
            return loaded.dwarf_open;
        }
        return false;
    }

    /// Each module whose symbols an address needed and could not be read.
    pub fn problems(symbolizer: *const Symbolizer, arena: std.mem.Allocator) ![]const Problem {
        var found: std.ArrayList(Problem) = .empty;
        for (symbolizer.states, symbolizer.modules) |state, module| switch (state) {
            .refused => |reason| try found.append(arena, .{ .path = module.path, .reason = reason }),
            else => {},
        };
        return found.items;
    }

    fn moduleIndexOf(symbolizer: *const Symbolizer, address: u64) ?usize {
        for (symbolizer.modules, 0..) |module, index| if (module.holds(address)) return index;
        return null;
    }

    fn resolve(symbolizer: *Symbolizer, address: u64) ?Location {
        const index = symbolizer.moduleIndexOf(address) orelse return null;
        const loaded = symbolizer.load(index) orelse return null;
        var location = loaded.locate(address -% loaded.bias) orelse return null;
        if (location.file) |path| location.file = symbolizer.relative(path);
        return location;
    }

    /// A source file's path as a report names it: under the working
    /// directory, relative to it; in Zig's standard library, from `std/`.
    fn relative(symbolizer: *const Symbolizer, path: []const u8) []const u8 {
        const base = symbolizer.working_directory;
        if (base.len > 0 and path.len > base.len and std.mem.startsWith(u8, path, base) and path[base.len] == std.fs.path.sep) return path[base.len + 1 ..];
        if (std.mem.lastIndexOf(u8, path, "/lib/std/")) |at| return path[at + "/lib/".len ..];
        return path;
    }

    fn load(symbolizer: *Symbolizer, index: usize) ?*Loaded {
        switch (symbolizer.states[index]) {
            .read => |loaded| return loaded,
            .refused => return null,
            .unread => {},
        }
        if (!supported) {
            symbolizer.states[index] = .{ .refused = if (builtin.os.tag == .windows) "symbols: the PDB is not read yet" else "symbols: read only from DWARF beside an ELF" };
            return null;
        }
        const module = symbolizer.modules[index];
        const loaded = shared_modules.get(symbolizer.io, module) catch |err| {
            symbolizer.states[index] = .{ .refused = std.fmt.allocPrint(symbolizer.arena, "symbols: {s} could not be read ({t})", .{ module.path, err }) catch "symbols: a module could not be read" };
            return null;
        };
        if (loaded.refusal) |reason| {
            symbolizer.states[index] = .{ .refused = reason };
            return null;
        }
        symbolizer.states[index] = .{ .read = loaded };
        return loaded;
    }
};

/// The debug information of each module read so far in this process, by
/// path and build id, so a second trace of the same build reads it once.
const SharedModules = struct {
    loaded: std.ArrayList(*Loaded) = .empty,

    fn get(shared: *SharedModules, io: std.Io, module: format.Module) !*Loaded {
        for (shared.loaded.items) |loaded| {
            if (loaded.base == module.base and std.mem.eql(u8, loaded.path, module.path) and std.mem.eql(u8, loaded.expected_build_id, module.build_id)) return loaded;
        }
        const gpa = std.heap.smp_allocator;
        const loaded = try gpa.create(Loaded);
        loaded.* = try Loaded.read(gpa, io, module);
        try shared.loaded.append(gpa, loaded);
        return loaded;
    }
};

var shared_modules: SharedModules = .{};

const Loaded = struct {
    path: []const u8,
    base: u64,
    expected_build_id: []const u8,
    bias: u64 = 0,
    elf: ?std.debug.ElfFile = null,
    dwarf_open: bool = false,
    refusal: ?[]const u8 = null,
    objects: []const Object = &.{},
    gpa: std.mem.Allocator,

    const Object = struct { start: u64, end: u64, name: []const u8 };

    fn read(gpa: std.mem.Allocator, io: std.Io, module: format.Module) !Loaded {
        var loaded: Loaded = .{
            .path = try gpa.dupe(u8, module.path),
            .base = module.base,
            .expected_build_id = try gpa.dupe(u8, module.build_id),
            .gpa = gpa,
        };
        if (comptime !supported) return loaded;
        var file = std.Io.Dir.cwd().openFile(io, module.path, .{}) catch {
            loaded.refusal = try std.fmt.allocPrint(gpa, "symbols: {s} is gone", .{module.path});
            return loaded;
        };
        defer file.close(io);
        var elf = std.debug.ElfFile.load(gpa, io, file, if (module.build_id.len > 0) module.build_id else null, &.none) catch |err| {
            loaded.refusal = try std.fmt.allocPrint(gpa, "symbols: {s} is not an ELF that can be read ({t})", .{ module.path, err });
            return loaded;
        };
        const found_build_id = buildIdOf(elf.mapped_file) orelse "";
        if (module.build_id.len > 0 and !std.mem.eql(u8, found_build_id, module.build_id)) {
            loaded.refusal = try std.fmt.allocPrint(gpa, "symbols: {s} has build id {x}, not the run's {x}: it was rebuilt since", .{ module.path, found_build_id, module.build_id });
            elf.deinit(gpa);
            return loaded;
        }
        loaded.bias = module.base -% lowestLoadAddress(elf.mapped_file);
        if (elf.dwarf) |*dwarf| {
            if (dwarf.open(gpa, elf.endian)) |_| {
                loaded.dwarf_open = true;
            } else |_| {}
        }
        loaded.objects = try objectsOf(gpa, &elf);
        loaded.elf = elf;
        return loaded;
    }

    fn locate(loaded: *Loaded, address: u64) ?Location {
        const elf = &(loaded.elf orelse return null);
        if (loaded.dwarf_open) {
            const dwarf = &elf.dwarf.?;
            const name = dwarf.getSymbolName(address);
            if (dwarf.findCompileUnit(elf.endian, address)) |compile_unit| {
                if (dwarf.getLineNumberInfo(loaded.gpa, loaded.gpa, elf.endian, compile_unit, address)) |source| {
                    return .{ .function = shortName(name orelse "?"), .file = source.file_name, .line = std.math.lossyCast(u32, source.line) };
                } else |_| {}
            } else |_| {}
            if (name) |function| return .{ .function = shortName(function) };
        }
        const symbol = elf.searchSymtab(loaded.gpa, address) catch return null;
        return .{ .function = shortName(symbol.name orelse return null) };
    }

    /// The function that holds `address` as compiled, at the last line
    /// before `address` outside the code inlined into it; null when
    /// `address` is in no inlined code.
    fn locateHolder(loaded: *Loaded, address: u64) ?Location {
        const elf = &(loaded.elf orelse return null);
        if (!loaded.dwarf_open) return null;
        const dwarf = &elf.dwarf.?;
        const functions = dwarf.func_list.items;
        const holder_index = for (functions, 0..) |function, index| {
            const range = function.pc_range orelse continue;
            if (function.name != null and address >= range.start and address < range.end) break index;
        } else return null;
        const holder = functions[holder_index].pc_range.?;
        var inlined: std.ArrayList(struct { start: u64, end: u64 }) = .empty;
        defer inlined.deinit(loaded.gpa);
        var inside_inlined = false;
        for (functions[holder_index + 1 ..]) |function| {
            const range = function.pc_range orelse continue;
            if (range.start < holder.start or range.end > holder.end) {
                if (range.start >= holder.end) break;
                continue;
            }
            if (range.start == holder.start and range.end == holder.end) continue;
            inlined.append(loaded.gpa, .{ .start = range.start, .end = range.end }) catch return null;
            if (address >= range.start and address < range.end) inside_inlined = true;
        }
        if (!inside_inlined) return null;
        const compile_unit = dwarf.findCompileUnit(elf.endian, address) catch return null;
        _ = dwarf.getLineNumberInfo(loaded.gpa, loaded.gpa, elf.endian, compile_unit, address) catch return null;
        const cache = compile_unit.src_loc_cache orelse return null;
        const addresses = cache.line_table.keys();
        const entries = cache.line_table.values();
        var at = std.sort.upperBound(u64, addresses, address, struct {
            fn order(context: u64, item: u64) std.math.Order {
                return std.math.order(context, item);
            }
        }.order);
        rows: while (at > 0) {
            at -= 1;
            const row_address = addresses[at];
            if (row_address < holder.start) return null;
            for (inlined.items) |range| {
                if (row_address >= range.start and row_address < range.end) continue :rows;
            }
            const entry = entries[at];
            if (entry.isInvalid()) continue;
            const file_index = entry.file - @intFromBool(cache.version < 5);
            if (file_index >= cache.files.len) continue;
            const file_entry = cache.files[file_index];
            if (file_entry.dir_index >= cache.directories.len) continue;
            const path = std.fs.path.join(loaded.gpa, &.{ cache.directories[file_entry.dir_index].path, file_entry.path }) catch return null;
            return .{ .function = shortName(functions[holder_index].name.?), .file = path, .line = entry.line };
        }
        return null;
    }

    fn objectAt(loaded: *const Loaded, address: u64) ?[]const u8 {
        const objects = loaded.objects;
        var low: usize = 0;
        var high: usize = objects.len;
        while (low < high) {
            const middle = (low + high) / 2;
            if (objects[middle].start <= address) low = middle + 1 else high = middle;
        }
        if (low == 0) return null;
        const object = objects[low - 1];
        return if (address < object.end) object.name else null;
    }
};

/// A file of Zig's standard library or of the collector, which a call
/// site walks past.
pub fn isLibraryFile(path: []const u8) bool {
    const markers = [_][]const u8{ "/lib/std/", "/zui_profile/" };
    for (markers) |marker| if (std.mem.indexOf(u8, path, marker) != null) return true;
    return std.mem.startsWith(u8, path, "std/") or std.mem.startsWith(u8, path, "zui_profile/");
}

/// A function's name without the namespaces Zig's debug information puts
/// before it: `zui.context.Context(...).endFrame` is `endFrame`.
pub fn shortName(qualified: []const u8) []const u8 {
    var depth: usize = 0;
    var last_dot: ?usize = null;
    for (qualified, 0..) |byte, index| switch (byte) {
        '(' => depth += 1,
        ')' => depth -|= 1,
        '.' => if (depth == 0) {
            last_dot = index;
        },
        else => {},
    };
    const start = if (last_dot) |dot| dot + 1 else 0;
    return if (start < qualified.len) qualified[start..] else qualified;
}

const ElfView = struct {
    bytes: []const u8,
    wide: bool,

    fn of(bytes: []const u8) ?ElfView {
        if (bytes.len < 64 or !std.mem.eql(u8, bytes[0..4], "\x7fELF") or bytes[5] != 1) return null;
        return .{ .bytes = bytes, .wide = switch (bytes[4]) {
            1 => false,
            2 => true,
            else => return null,
        } };
    }

    fn int(view: ElfView, comptime T: type, at: usize) T {
        if (at + @sizeOf(T) > view.bytes.len) return 0;
        return std.mem.readInt(T, view.bytes[at..][0..@sizeOf(T)], .little);
    }

    fn word(view: ElfView, at_wide: usize, at_narrow: usize) u64 {
        return if (view.wide) view.int(u64, at_wide) else view.int(u32, at_narrow);
    }

    const ProgramHeader = struct { kind: u32, offset: u64, vaddr: u64, file_size: u64 };

    fn programHeaders(view: ElfView, visit: anytype) void {
        const table = view.word(32, 28);
        const entry_size: u64 = view.int(u16, if (view.wide) 54 else 42);
        const count: u64 = view.int(u16, if (view.wide) 56 else 44);
        for (0..count) |index| {
            const at: usize = @intCast(table + index * entry_size);
            const header: ProgramHeader = if (view.wide)
                .{ .kind = view.int(u32, at), .offset = view.int(u64, at + 8), .vaddr = view.int(u64, at + 16), .file_size = view.int(u64, at + 32) }
            else
                .{ .kind = view.int(u32, at), .offset = view.int(u32, at + 4), .vaddr = view.int(u32, at + 8), .file_size = view.int(u32, at + 16) };
            visit.see(view, header);
        }
    }
};

fn lowestLoadAddress(bytes: []const u8) u64 {
    const view = ElfView.of(bytes) orelse return 0;
    const Lowest = struct {
        address: ?u64 = null,
        fn see(lowest: *@This(), _: ElfView, header: ElfView.ProgramHeader) void {
            const loadable = 1;
            if (header.kind != loadable) return;
            const page_start = std.mem.alignBackward(u64, header.vaddr, 4096);
            lowest.address = @min(lowest.address orelse page_start, page_start);
        }
    };
    var lowest: Lowest = .{};
    view.programHeaders(&lowest);
    return lowest.address orelse 0;
}

fn buildIdOf(bytes: []const u8) ?[]const u8 {
    const view = ElfView.of(bytes) orelse return null;
    const Found = struct {
        build_id: ?[]const u8 = null,
        fn see(found: *@This(), seen: ElfView, header: ElfView.ProgramHeader) void {
            const note_segment = 4;
            if (header.kind != note_segment or found.build_id != null) return;
            if (header.offset > seen.bytes.len) return;
            const notes = seen.bytes[@intCast(header.offset)..@intCast(@min(seen.bytes.len, header.offset + header.file_size))];
            var at: usize = 0;
            while (notes.len - at >= 12) {
                const name_size = std.mem.readInt(u32, notes[at..][0..4], .little);
                const description_size = std.mem.readInt(u32, notes[at + 4 ..][0..4], .little);
                const note_type = std.mem.readInt(u32, notes[at + 8 ..][0..4], .little);
                const name_at = at + 12;
                const description_at = name_at + std.mem.alignForward(usize, name_size, 4);
                const next = description_at + std.mem.alignForward(usize, description_size, 4);
                if (next > notes.len) return;
                const gnu_build_id = 3;
                if (note_type == gnu_build_id and name_size == 4 and std.mem.eql(u8, notes[name_at..][0..4], "GNU\x00")) {
                    found.build_id = notes[description_at..][0..description_size];
                    return;
                }
                at = next;
            }
        }
    };
    var found: Found = .{};
    view.programHeaders(&found);
    return found.build_id;
}

fn objectsOf(gpa: std.mem.Allocator, elf: *const std.debug.ElfFile) ![]const Loaded.Object {
    const symtab = elf.symtab orelse return &.{};
    const strtab = elf.strtab orelse return &.{};
    if (!elf.is_64 or symtab.entry_size != @sizeOf(std.elf.Elf64_Sym)) return &.{};
    const symbols: []align(1) const std.elf.Elf64_Sym = @ptrCast(symtab.bytes[0 .. symtab.bytes.len / @sizeOf(std.elf.Elf64_Sym) * @sizeOf(std.elf.Elf64_Sym)]);
    var objects: std.ArrayList(Loaded.Object) = .empty;
    for (symbols) |symbol| {
        const object_symbol = 1;
        if (symbol.st_info & 0xf != object_symbol or symbol.st_size == 0 or symbol.st_name >= strtab.len) continue;
        try objects.append(gpa, .{ .start = symbol.st_value, .end = symbol.st_value + symbol.st_size, .name = std.mem.sliceTo(strtab[symbol.st_name..], 0) });
    }
    std.mem.sortUnstable(Loaded.Object, objects.items, {}, struct {
        fn lessThan(_: void, a: Loaded.Object, b: Loaded.Object) bool {
            return a.start < b.start;
        }
    }.lessThan);
    return objects.items;
}
