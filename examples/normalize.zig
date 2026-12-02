//! Normalize UTF-8 text into a reusable caller buffer.
//!
//! `normalizeFormInto` appends to the buffer and returns whether the text
//! changed. Reusing one buffer keeps its capacity across calls.

const std = @import("std");
const icuz = @import("icuz");

pub fn main() !void {
    const allocator = std.heap.smp_allocator;
    const decomposed = "Cafe\u{0301} A\u{030A}ngstro\u{0308}m";
    var buffer = std.ArrayList(u8).empty;
    defer buffer.deinit(allocator);

    const changed = try icuz.normalization.normalizeFormInto(
        allocator,
        decomposed,
        .nfc,
        &buffer,
    );
    std.debug.print("input: {s}\n", .{decomposed});
    std.debug.print("NFC:   {s} ({s})\n", .{
        buffer.items,
        if (changed) "changed" else "unchanged",
    });

    buffer.clearRetainingCapacity();
    _ = try icuz.normalization.normalizeFormInto(
        allocator,
        "café",
        .nfd,
        &buffer,
    );
    std.debug.print("NFD:   {s}\n", .{buffer.items});
}
