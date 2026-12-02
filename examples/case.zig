//! Simple lower/upper and full case folding into a caller buffer.

const std = @import("std");
const icuz = @import("icuz");

pub fn main() !void {
    const allocator = std.heap.smp_allocator;
    const text = "Straße İSTANBUL ΣΟΦΟΣ";
    var buffer = std.ArrayList(u8).empty;
    defer buffer.deinit(allocator);

    try icuz.case.lowerInto(allocator, text, &buffer);
    std.debug.print("lower: {s}\n", .{buffer.items});

    buffer.clearRetainingCapacity();
    try icuz.case.upperInto(allocator, text, &buffer);
    std.debug.print("upper: {s}\n", .{buffer.items});

    buffer.clearRetainingCapacity();
    try icuz.case.foldInto(allocator, text, &buffer);
    std.debug.print("fold:  {s}\n", .{buffer.items});
}
