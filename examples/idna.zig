//! UTS #46 domain conversion with caller-owned buffers.

const std = @import("std");
const icuz = @import("icuz");

pub fn main() !void {
    const allocator = std.heap.smp_allocator;
    var buffer = std.ArrayList(u8).empty;
    defer buffer.deinit(allocator);

    const ascii = try icuz.idna.toAsciiInto(
        allocator,
        "münchen.de",
        .{},
        &buffer,
    );
    std.debug.print("toASCII:   {s} (had_error={})\n", .{
        buffer.items,
        ascii.had_error,
    });

    buffer.clearRetainingCapacity();
    const unicode = try icuz.idna.toUnicodeInto(
        allocator,
        "xn--mnchen-3ya.de",
        .{},
        &buffer,
    );
    std.debug.print("toUnicode: {s} (had_error={})\n", .{
        buffer.items,
        unicode.had_error,
    });
}
