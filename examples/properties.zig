//! Scalar properties, script classification, and a UnicodeSet pattern.

const std = @import("std");
const icuz = @import("icuz");

pub fn main() !void {
    const allocator = std.heap.smp_allocator;
    const samples = [_]u21{ 'A', 'ß', '世', 0x1F600 };
    for (samples) |codepoint| {
        std.debug.print(
            "U+{X:0>6}: category={s} script={s} alphabetic={}\n",
            .{
                codepoint,
                @tagName(icuz.properties.category(codepoint)),
                @tagName(icuz.script.forCodepoint(codepoint)),
                icuz.properties.isAlphabetic(codepoint),
            },
        );
    }

    var set = try icuz.set.parse(allocator, "[A-Z]");
    defer set.deinit();
    std.debug.print("'A' in [A-Z]: {}, 'a' in [A-Z]: {}\n", .{
        set.contains('A'),
        set.contains('a'),
    });
}
