//! Native atom boundaries and parity with the official Unicode 17 rules.

const std = @import("std");
const scalar_value = @import("../scalar/root.zig");
const native = @import("scalar_iterator.zig");
const legacy = @import("iterator.zig");

const Scalar = scalar_value.SourceScalar;
const testing = std.testing;

test "native scalar line break keeps independent duplicate and EOF objects" {
    const scalars = [_]Scalar{
        .{ .codepoint = 0xfffc, .byte_start = 0, .byte_len = 0 },
        .{ .codepoint = 0xfffc, .byte_start = 0, .byte_len = 0 },
        .{ .codepoint = 'A', .byte_start = 0, .byte_len = 1 },
        .{ .codepoint = 0xfffc, .byte_start = 1, .byte_len = 0 },
        .{ .codepoint = 0xfffc, .byte_start = 1, .byte_len = 0 },
    };
    var iterator = try native.ScalarIterator.initValidated(&scalars);
    try testing.expectEqual(scalars[0..].ptr, iterator.scalars.ptr);
    const expected = [_]native.ScalarBreak{
        .{ .byte_offset = 0, .scalar_boundary = 1, .kind = .soft },
        .{ .byte_offset = 0, .scalar_boundary = 2, .kind = .soft },
        .{ .byte_offset = 1, .scalar_boundary = 3, .kind = .soft },
        .{ .byte_offset = 1, .scalar_boundary = 4, .kind = .soft },
        .{ .byte_offset = 1, .scalar_boundary = 5, .kind = .hard },
    };
    for (expected) |opportunity| {
        try testing.expectEqualDeep(opportunity, iterator.next().?);
    }
    try testing.expect(iterator.next() == null);
    try testing.expect(iterator.next() == null);
}

test "native scalar line break emits terminal for object-only zero-byte input" {
    const scalars = [_]Scalar{
        .{ .codepoint = 0xfffc, .byte_start = 0, .byte_len = 0 },
        .{ .codepoint = 0xfffc, .byte_start = 0, .byte_len = 0 },
    };
    var iterator = native.ScalarIterator.init(scalars[0..1]);
    try testing.expectEqualDeep(native.ScalarBreak{
        .byte_offset = 0,
        .scalar_boundary = 1,
        .kind = .hard,
    }, iterator.next().?);
    try testing.expect(iterator.next() == null);

    iterator = native.ScalarIterator.init(&scalars);
    try testing.expectEqualDeep(native.ScalarBreak{
        .byte_offset = 0,
        .scalar_boundary = 1,
        .kind = .soft,
    }, iterator.next().?);
    try testing.expectEqualDeep(native.ScalarBreak{
        .byte_offset = 0,
        .scalar_boundary = 2,
        .kind = .hard,
    }, iterator.next().?);
    try testing.expect(iterator.next() == null);

    iterator = try native.ScalarIterator.initValidated(&.{});
    try testing.expect(iterator.next() == null);
}

test "native scalar line break uses authored source spans and validates metadata" {
    const scalars = [_]Scalar{
        .{ .codepoint = 'A', .byte_start = 8, .byte_len = 1 },
        .{ .codepoint = 0xfffc, .byte_start = 12, .byte_len = 0 },
        .{ .codepoint = 0xfffc, .byte_start = 12, .byte_len = 0 },
        .{ .codepoint = 'B', .byte_start = 15, .byte_len = 1 },
    };
    var iterator = try native.ScalarIterator.initValidated(&scalars);
    const expected = [_]native.ScalarBreak{
        .{ .byte_offset = 12, .scalar_boundary = 1, .kind = .soft },
        .{ .byte_offset = 12, .scalar_boundary = 2, .kind = .soft },
        .{ .byte_offset = 15, .scalar_boundary = 3, .kind = .soft },
        .{ .byte_offset = 16, .scalar_boundary = 4, .kind = .hard },
    };
    for (expected) |opportunity| {
        try testing.expectEqualDeep(opportunity, iterator.next().?);
    }
    try testing.expect(iterator.next() == null);

    try testing.expectError(error.InvalidScalar, native.ScalarIterator.initValidated(&.{
        .{ .codepoint = 0xd800, .byte_start = 0, .byte_len = 1 },
    }));
    try testing.expectError(error.InvalidScalar, native.ScalarIterator.initValidated(&.{
        .{ .codepoint = 0x110000, .byte_start = 0, .byte_len = 1 },
    }));
    try testing.expectError(error.InvalidSourceMapping, native.ScalarIterator.initValidated(&.{
        .{ .codepoint = 'A', .byte_start = 0, .byte_len = 0 },
    }));
    try testing.expectError(error.InvalidSourceMapping, native.ScalarIterator.initValidated(&.{
        .{ .codepoint = 'A', .byte_start = 1, .byte_len = 1 },
        .{ .codepoint = 0xfffc, .byte_start = 0, .byte_len = 0 },
    }));
    try testing.expectError(error.InvalidSourceMapping, native.ScalarIterator.initValidated(&.{
        .{ .codepoint = 0x1f600, .byte_start = 0, .byte_len = 4 },
        .{ .codepoint = 0xfffc, .byte_start = 2, .byte_len = 0 },
    }));
    try testing.expectError(error.InvalidSourceMapping, native.ScalarIterator.initValidated(&.{
        .{ .codepoint = 'A', .byte_start = std.math.maxInt(usize), .byte_len = 1 },
    }));
}

test "native scalar line break matches literal UTF8 for contextual UAX14 rules" {
    const samples = [_][]const u8{
        "",
        "give book(s).",
        "\u{fffc}\u{fffc}",
        "\u{fffc}a\u{fffc}\u{fffc}",
        "a\r\n\u{fffc}b\r\u{fffc}\n\u{fffc}",
        "a\u{2060}\u{fffc}b\u{fffc}\u{a0}c",
        "\u{200b}  \u{fffc}x\u{fffc}",
        "\u{fffc}\u{301}a\u{fffc}\u{200d}b\u{fffc}",
        "\u{fffc}(\u{fffc})!\u{fffc}/x\u{fffc}",
        "\u{201c}  \u{fffc}a\u{201d}\u{fffc}",
        "\u{4e00}\u{201c}\u{301}\u{fffc}\u{201d}\u{301}\u{4e8c}",
        "\u{4e00}\u{201c}\u{301}\u{4e8c}\u{201d}\u{4e09}\u{fffc}",
        "$\u{fffc}(.12)\u{fffc}% $ (\u{fffc}.12) $ (.\u{fffc}12)",
        "$ (\u{301}.\u{301}12) \u{fffc} .\u{301}12\u{fffc}",
        "\u{5d0}-\u{fffc}a\u{fffc}\u{5d1}/\u{5d2}",
        "\u{1100}\u{1161}\u{11a8}\u{fffc}\u{ac00}\u{11a8}%",
        "\u{11003}\u{11005}\u{11046}\u{11005}\u{fffc}\u{25cc}\u{1b44}",
        "\u{1f469}\u{1f3fd}\u{200d}\u{1f4bb}\u{fffc}\u{1f469}\u{200d}\u{fffc}\u{1f4bb}",
        "\u{1f1fa}\u{1f1f8}\u{fffc}\u{1f1e8}\u{301}\u{1f1e6}\u{1f1ef}\u{1f1f5}",
    };
    for (samples) |text| {
        var scalars: [256]Scalar = undefined;
        var expanded_boundaries: [257]usize = undefined;
        var count: usize = 0;
        var utf8_cursor: usize = 0;
        var source_cursor: usize = 0;
        expanded_boundaries[0] = 0;
        while (scalar_value.decodeValid(text, utf8_cursor)) |decoded| {
            const length = decoded.next - utf8_cursor;
            const source_length = if (decoded.codepoint == 0xfffc) 0 else length;
            scalars[count] = .{
                .codepoint = decoded.codepoint,
                .byte_start = source_cursor,
                .byte_len = @intCast(source_length),
            };
            count += 1;
            expanded_boundaries[count] = decoded.next;
            utf8_cursor = decoded.next;
            source_cursor += source_length;
        }
        try expectParity(text, scalars[0..count], expanded_boundaries[0 .. count + 1]);
    }
}

test "native scalar line break Unicode 17 conformance and UTF8 parity" {
    const fixture = @embedFile("conformance.bin");
    try testing.expect(fixture.len >= 12);
    try testing.expectEqualStrings("CJLT", fixture[0..4]);
    try testing.expectEqual(@as(u8, 2), fixture[4]);
    try testing.expectEqual(@as(u8, 17), fixture[5]);
    const case_count = std.mem.readInt(u32, fixture[8..12], .little);
    try testing.expectEqual(@as(u32, 19338), case_count);

    var offset: usize = 12;
    for (0..case_count) |case_index| {
        const count: usize = fixture[offset];
        offset += 1;
        const expected = fixture[offset..][0 .. count + 1];
        offset += count + 1;
        const codepoints = fixture[offset..][0 .. count * 4];
        offset += count * 4;

        var scalars: [256]Scalar = undefined;
        var utf8: [1024]u8 = undefined;
        var expanded_boundaries: [257]usize = undefined;
        var utf8_len: usize = 0;
        expanded_boundaries[0] = 0;
        for (0..count) |index| {
            const codepoint: u21 = @intCast(std.mem.readInt(u32, codepoints[index * 4 ..][0..4], .little));
            const length = try std.unicode.utf8Encode(codepoint, utf8[utf8_len..]);
            scalars[index] = .{
                .codepoint = codepoint,
                .byte_start = utf8_len,
                .byte_len = length,
            };
            utf8_len += length;
            expanded_boundaries[index + 1] = utf8_len;
        }

        // Validate against the official boundary mask independently of the
        // UTF-8 implementation, then also compare hard/soft classifications.
        var iterator = try native.ScalarIterator.initValidated(scalars[0..count]);
        for (expected, 0..) |allowed, boundary| {
            if (allowed == 0) continue;
            const actual = iterator.next() orelse return error.MissingNativeLineBreak;
            if (actual.scalar_boundary != boundary) {
                std.debug.print("native line case={d} expected boundary={d} actual={d}\n", .{ case_index, boundary, actual.scalar_boundary });
                return error.NativeLineBreakConformanceMismatch;
            }
            try testing.expectEqual(expanded_boundaries[boundary], actual.byte_offset);
        }
        try testing.expect(iterator.next() == null);
        try expectParity(utf8[0..utf8_len], scalars[0..count], expanded_boundaries[0 .. count + 1]);

        // Every official U+FFFC case also runs with native zero-byte objects.
        // Semantics stay at scalar boundaries while original byte offsets
        // shrink and may become duplicated.
        var source_cursor: usize = 0;
        for (scalars[0..count]) |*entry| {
            entry.byte_start = source_cursor;
            if (entry.codepoint == 0xfffc) entry.byte_len = 0;
            source_cursor += entry.byte_len;
        }
        try expectParity(utf8[0..utf8_len], scalars[0..count], expanded_boundaries[0 .. count + 1]);
    }
    try testing.expectEqual(fixture.len, offset);
}

fn expectParity(text: []const u8, scalars: []const Scalar, expanded_boundaries: []const usize) !void {
    var utf8_iterator = legacy.breaksAssumeValid(text);
    var scalar_iterator = try native.ScalarIterator.initValidated(scalars);
    var scalar_boundary: usize = 0;
    while (utf8_iterator.next()) |expected| {
        while (expanded_boundaries[scalar_boundary] < expected.byte_offset) {
            scalar_boundary += 1;
        }
        try testing.expectEqual(expected.byte_offset, expanded_boundaries[scalar_boundary]);
        const actual = scalar_iterator.next() orelse return error.MissingNativeLineBreak;
        const expected_byte_offset = if (scalar_boundary == scalars.len)
            scalars[scalars.len - 1].byteEnd()
        else
            scalars[scalar_boundary].byte_start;
        try testing.expectEqual(scalar_boundary, actual.scalar_boundary);
        try testing.expectEqual(expected_byte_offset, actual.byte_offset);
        try testing.expectEqual(expected.kind, actual.kind);
    }
    try testing.expect(scalar_iterator.next() == null);
}
