//! Shape Arabic text through the UTF-16 caller-buffer API.

const std = @import("std");
const icuz = @import("icuz");

pub fn main() !void {
    const allocator = std.heap.smp_allocator;
    const text = "السلام عليكم";
    const units = try std.unicode.utf8ToUtf16LeAlloc(allocator, text);
    defer allocator.free(units);

    var shaped = std.ArrayList(u16).empty;
    defer shaped.deinit(allocator);
    try icuz.shape.shapeArabicUtf16Into(
        allocator,
        units,
        .{ .letters = .shape },
        &shaped,
    );

    const utf8 = try std.unicode.utf16LeToUtf8Alloc(allocator, shaped.items);
    defer allocator.free(utf8);
    std.debug.print("input:  {s}\n", .{text});
    std.debug.print("shaped: {s}\n", .{utf8});
}
