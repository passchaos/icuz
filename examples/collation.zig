//! Sort strings with a locale collator.
//!
//! Swedish orders å, ä, and ö after z, so byte order is not collation order.

const std = @import("std");
const icuz = @import("icuz");

pub fn main() !void {
    const allocator = std.heap.smp_allocator;
    var collator = icuz.collation.Collator.init(.{ .locale = "sv" });
    var key_a = std.ArrayList(u32).empty;
    defer key_a.deinit(allocator);
    var key_b = std.ArrayList(u32).empty;
    defer key_b.deinit(allocator);

    const words = [_][]const u8{ "öar", "zebra", "åland", "äpple", "oxe" };
    var sorted: [words.len][]const u8 = words;
    var i: usize = 1;
    while (i < sorted.len) : (i += 1) {
        const current = sorted[i];
        var j = i;
        while (j > 0) {
            const order = try collator.compare(
                allocator,
                current,
                sorted[j - 1],
                &key_a,
                &key_b,
            );
            if (order != .lt) break;
            sorted[j] = sorted[j - 1];
            j -= 1;
        }
        sorted[j] = current;
    }
    std.debug.print("Swedish order:", .{});
    for (sorted) |word| std.debug.print(" {s}", .{word});
    std.debug.print("\n", .{});
}
