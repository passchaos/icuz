//! Convert between UTF-8 and legacy encodings with caller-owned buffers.

const std = @import("std");
const icuz = @import("icuz");

pub fn main() !void {
    const allocator = std.heap.smp_allocator;
    var encoded = std.ArrayList(u8).empty;
    defer encoded.deinit(allocator);
    var decoded = std.ArrayList(u8).empty;
    defer decoded.deinit(allocator);

    try icuz.charset.convertInto(
        allocator,
        "こんにちは世界",
        .utf8,
        .shift_jis,
        &encoded,
        .{},
    );
    std.debug.print("Shift_JIS: {d} bytes\n", .{encoded.items.len});

    encoded.clearRetainingCapacity();
    try icuz.charset.convertInto(
        allocator,
        "café naïve",
        .utf8,
        .windows_1252,
        &encoded,
        .{},
    );
    std.debug.print("windows-1252: {any}\n", .{encoded.items});

    try icuz.charset.convertInto(
        allocator,
        encoded.items,
        .windows_1252,
        .utf8,
        &decoded,
        .{},
    );
    std.debug.print("round trip: {s}\n", .{decoded.items});
}
