//! UTF-16 case mapping and folding into caller-owned buffers.
//!
//! The mappings are the same tables the UTF-8 path uses. Working in UTF-16
//! avoids re-decoding and re-encoding non-ASCII scalars, which is how ICU's
//! `u_strToLower` family operates.

const std = @import("std");
const full = @import("full.zig");
const full_data = @import("full_data.zig");
const data = @import("data.zig");

pub const Error = error{ InvalidUtf16, OutOfMemory };

/// Append the simple lowercase mapping of UTF-16 text to `output`.
pub fn lowerInto(
    allocator: std.mem.Allocator,
    units: []const u16,
    output: *std.ArrayList(u16),
) Error!void {
    return mapInto(allocator, units, .lower, .simple, output);
}

/// Append the simple uppercase mapping of UTF-16 text to `output`.
pub fn upperInto(
    allocator: std.mem.Allocator,
    units: []const u16,
    output: *std.ArrayList(u16),
) Error!void {
    return mapInto(allocator, units, .upper, .simple, output);
}

/// Append the full case folding of UTF-16 text to `output`.
pub fn foldInto(
    allocator: std.mem.Allocator,
    units: []const u16,
    output: *std.ArrayList(u16),
) Error!void {
    // The fold instantiation stays out of line so its run scan keeps a
    // stable placement; the simple mappings keep the inlined body.
    return foldIntoOutOfLine(allocator, units, output);
}

noinline fn foldIntoOutOfLine(
    allocator: std.mem.Allocator,
    units: []const u16,
    output: *std.ArrayList(u16),
) Error!void {
    return mapInto(allocator, units, .lower, .fold, output);
}

const Mode = enum { simple, fold };

/// Vector width for the ASCII run scanner.
const ascii_chunk = 16;

/// Map a long ASCII run whose first window is already known to be ASCII, and
/// return the offset just past it. Kept out of line so `mapInto`'s short-run
/// path stays compact.
noinline fn mapAsciiRunLong(
    comptime kind: full_data.Kind,
    allocator: std.mem.Allocator,
    units: []const u16,
    start: usize,
    output: *std.ArrayList(u16),
) error{OutOfMemory}!usize {
    var run_end = start + ascii_chunk;
    while (run_end + ascii_chunk <= units.len) {
        const chunk: @Vector(ascii_chunk, u16) =
            units[run_end..][0..ascii_chunk].*;
        const high: @Vector(ascii_chunk, bool) =
            chunk >= @as(@Vector(ascii_chunk, u16), @splat(0x80));
        const bits: u16 = @bitCast(high);
        if (bits != 0) {
            run_end += @ctz(bits);
            break;
        }
        run_end += ascii_chunk;
    }
    while (run_end < units.len and units[run_end] < 0x80) {
        run_end += 1;
    }
    const run = units[start..run_end];
    if (output.unusedCapacitySlice().len < run.len) {
        try output.ensureUnusedCapacity(allocator, run.len);
    }
    const dest = output.unusedCapacitySlice();
    var offset: usize = 0;
    while (offset + ascii_chunk <= run.len) : (offset += ascii_chunk) {
        const chunk: @Vector(ascii_chunk, u16) =
            run[offset..][0..ascii_chunk].*;
        dest[offset..][0..ascii_chunk].* = asciiMap(chunk, kind);
    }
    while (offset < run.len) : (offset += 1) {
        dest[offset] = asciiMapScalar(run[offset], kind);
    }
    output.items.len += run.len;
    return run_end;
}

fn mapInto(
    allocator: std.mem.Allocator,
    units: []const u16,
    comptime kind: full_data.Kind,
    comptime mode: Mode,
    output: *std.ArrayList(u16),
) Error!void {
    output.clearRetainingCapacity();
    if (mode == .fold) full.ensureFoldInterest();
    // Simple mappings preserve the UTF-16 length, so one exact reservation
    // covers every write. Folding may expand and keeps checked appends.
    if (mode == .simple) {
        try output.ensureTotalCapacityPrecise(allocator, units.len);
    } else {
        try output.ensureTotalCapacityPrecise(allocator, units.len + 8);
    }
    var index: usize = 0;
    while (index < units.len) {
        const unit = units[index];
        if (unit < 0x80) {
            if (index + ascii_chunk <= units.len) {
                const chunk: @Vector(ascii_chunk, u16) =
                    units[index..][0..ascii_chunk].*;
                const high: @Vector(ascii_chunk, bool) =
                    chunk >= @as(@Vector(ascii_chunk, u16), @splat(0x80));
                const bits: u16 = @bitCast(high);
                if (bits == 0) {
                    // A full ASCII window opens a long run; map it out of
                    // line so the short-run path stays compact.
                    index = try mapAsciiRunLong(
                        kind,
                        allocator,
                        units,
                        index,
                        output,
                    );
                    continue;
                }
                // The run ends inside this window: one mapped store covers
                // it, so short runs cost a single load and store.
                const count = @ctz(bits);
                if (output.unusedCapacitySlice().len < ascii_chunk) {
                    try output.ensureUnusedCapacity(allocator, ascii_chunk);
                }
                output.unusedCapacitySlice()[0..ascii_chunk].* =
                    asciiMap(chunk, kind);
                output.items.len += count;
                index += count;
                continue;
            }
            // Fewer than one window remains: map the ASCII tail directly.
            var run_end = index + 1;
            while (run_end < units.len and units[run_end] < 0x80) {
                run_end += 1;
            }
            const run = units[index..run_end];
            if (output.unusedCapacitySlice().len < run.len) {
                try output.ensureUnusedCapacity(allocator, run.len);
            }
            const dest = output.unusedCapacitySlice();
            for (run, 0..) |ascii, offset| {
                dest[offset] = asciiMapScalar(ascii, kind);
            }
            output.items.len += run.len;
            index = run_end;
            continue;
        }
        var codepoint: u21 = unit;
        if (unit >= 0xd800 and unit <= 0xdbff) {
            if (index + 1 >= units.len) return error.InvalidUtf16;
            const low = units[index + 1];
            if (low < 0xdc00 or low > 0xdfff) return error.InvalidUtf16;
            codepoint = 0x10000 +
                (@as(u21, unit - 0xd800) << 10) +
                (low - 0xdc00);
            index += 2;
        } else if (unit >= 0xdc00 and unit <= 0xdfff) {
            return error.InvalidUtf16;
        } else {
            index += 1;
        }
        if (mode == .fold) {
            // Copy runs of identity BMP units in bulk; the per-unit fold
            // check still runs, but the output write is one memcpy.
            var run_end = index - 1;
            while (run_end < units.len) {
                const candidate = units[run_end];
                if (candidate >= 0xd800 and candidate <= 0xdfff) break;
                if (full.foldInteresting(candidate, true)) break;
                run_end += 1;
            }
            if (run_end > index - 1) {
                const run = units[index - 1 .. run_end];
                if (output.unusedCapacitySlice().len >= run.len) {
                    output.appendSliceAssumeCapacity(run);
                } else {
                    try output.appendSlice(allocator, run);
                }
                index = run_end;
                continue;
            }
            const may_map = full.foldInteresting(codepoint, true);
            if (may_map) {
                if (data.fullFold(codepoint)) |components| {
                    for (components) |component| {
                        try appendChecked(allocator, output, component);
                    }
                    continue;
                }
            }
            try appendChecked(allocator, output, codepoint);
            continue;
        }
        // Bulk-copy runs of identity BMP units; simple mappings are 1:1,
        // so the reserved capacity covers the whole run.
        var run_end = index - 1;
        while (run_end < units.len) {
            const candidate = units[run_end];
            if (candidate >= 0xd800 and candidate <= 0xdfff) break;
            if (full_data.interesting(candidate, kind, true)) break;
            run_end += 1;
        }
        if (run_end > index - 1) {
            output.appendSliceAssumeCapacity(units[index - 1 .. run_end]);
            index = run_end;
            continue;
        }
        const mapped = switch (kind) {
            .lower => full.simpleLowerFast(codepoint),
            .upper => full.simpleUpperFast(codepoint),
            .title => unreachable,
        };
        if (mapped < 0x10000) {
            output.appendAssumeCapacity(@intCast(mapped));
        } else {
            const value = mapped - 0x10000;
            output.appendAssumeCapacity(@intCast(0xd800 + (value >> 10)));
            output.appendAssumeCapacity(@intCast(0xdc00 + (value & 0x3ff)));
        }
    }
}

inline fn asciiMapScalar(unit: u16, comptime kind: full_data.Kind) u16 {
    return switch (kind) {
        .lower => if (unit >= 'A' and unit <= 'Z') unit + 0x20 else unit,
        .upper, .title => if (unit >= 'a' and unit <= 'z') unit - 0x20 else unit,
    };
}

inline fn asciiMap(
    chunk: @Vector(16, u16),
    comptime kind: full_data.Kind,
) @Vector(16, u16) {
    const Vector = @Vector(16, u16);
    const delta: Vector = @splat(0x20);
    const zero: Vector = @splat(0);
    return switch (kind) {
        .lower => chunk +% @select(
            u16,
            (chunk >= @as(Vector, @splat('A'))) &
                (chunk <= @as(Vector, @splat('Z'))),
            delta,
            zero,
        ),
        .upper, .title => chunk -% @select(
            u16,
            (chunk >= @as(Vector, @splat('a'))) &
                (chunk <= @as(Vector, @splat('z'))),
            delta,
            zero,
        ),
    };
}

inline fn appendChecked(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u16),
    codepoint: u21,
) Error!void {
    if (codepoint < 0x10000) {
        try output.append(allocator, @intCast(codepoint));
        return;
    }
    const value = codepoint - 0x10000;
    try output.ensureUnusedCapacity(allocator, 2);
    output.appendAssumeCapacity(@intCast(0xd800 + (value >> 10)));
    output.appendAssumeCapacity(@intCast(0xdc00 + (value & 0x3ff)));
}

test "UTF-16 mappings match the UTF-8 entry points" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;
    const cases = [_][]const u8{
        "Hello, world!",
        "Stra\u{00df}e",
        "\u{0130}stanbul",
        "\u{1e921}\u{1e922}",
        "\u{1100}\u{1161}\u{11a8}",
        "\u{03a3}\u{03bf}\u{03c6}\u{03bf}\u{03c2}",
        // Mixed scripts and supplementary scalars exercise the identity
        // run scan between interesting scalars.
        "Hello, \u{4e16}\u{754c}! caf\u{00e9} na\u{00ef}ve Stra\u{00df}e " ++
            "\u{1f600}\u{1f469}\u{200d}\u{1f4bb} e\u{0301}\u{0323} " ++
            "\u{05e9}\u{05dc}\u{05d5}\u{05dd} \u{0645}\u{0631}\u{062d}\u{0628}\u{0627} " ++
            "\u{0915}\u{094d}\u{0937}\u{093f} text.\n",
    };
    const case_root = @import("root.zig");
    for (cases) |text| {
        const units = try std.unicode.utf8ToUtf16LeAlloc(allocator, text);
        defer allocator.free(units);

        const lower = try case_root.lowerAlloc(allocator, text);
        defer allocator.free(lower);
        var lower16 = std.ArrayList(u16).empty;
        defer lower16.deinit(allocator);
        try lowerInto(allocator, units, &lower16);
        const lower_back = try std.unicode.utf16LeToUtf8Alloc(
            allocator,
            lower16.items,
        );
        defer allocator.free(lower_back);
        try testing.expectEqualStrings(lower, lower_back);

        const upper = try case_root.upperAlloc(allocator, text);
        defer allocator.free(upper);
        var upper16 = std.ArrayList(u16).empty;
        defer upper16.deinit(allocator);
        try upperInto(allocator, units, &upper16);
        const upper_back = try std.unicode.utf16LeToUtf8Alloc(
            allocator,
            upper16.items,
        );
        defer allocator.free(upper_back);
        try testing.expectEqualStrings(upper, upper_back);

        const folded = try case_root.foldAlloc(allocator, text);
        defer allocator.free(folded);
        var fold16 = std.ArrayList(u16).empty;
        defer fold16.deinit(allocator);
        try foldInto(allocator, units, &fold16);
        const fold_back = try std.unicode.utf16LeToUtf8Alloc(
            allocator,
            fold16.items,
        );
        defer allocator.free(fold_back);
        try testing.expectEqualStrings(folded, fold_back);
    }
    var out = std.ArrayList(u16).empty;
    defer out.deinit(allocator);
    try testing.expectError(
        error.InvalidUtf16,
        lowerInto(allocator, &[_]u16{0xd800}, &out),
    );
    try testing.expectError(
        error.InvalidUtf16,
        lowerInto(allocator, &[_]u16{0xdc00}, &out),
    );
}

test "simple UTF-16 mappings preserve the unit count" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;
    var out = std.ArrayList(u16).empty;
    defer out.deinit(allocator);
    var codepoint: u21 = 0;
    while (codepoint <= 0x10ffff) : (codepoint += 1) {
        if (codepoint >= 0xd800 and codepoint <= 0xdfff) continue;
        var units: [2]u16 = undefined;
        const length: usize = if (codepoint < 0x10000) blk: {
            units[0] = @intCast(codepoint);
            break :blk 1;
        } else blk: {
            const value = codepoint - 0x10000;
            units[0] = @intCast(0xd800 + (value >> 10));
            units[1] = @intCast(0xdc00 + (value & 0x3ff));
            break :blk 2;
        };
        try lowerInto(allocator, units[0..length], &out);
        try testing.expectEqual(length, out.items.len);
        try upperInto(allocator, units[0..length], &out);
        try testing.expectEqual(length, out.items.len);
    }
}
