//! Native source-free scalar items against literal marker/control oracles.

const std = @import("std");
const bidi = @import("paragraph.zig");

const Scalar = bidi.Scalar;
const object: u21 = 0xfffc;

test "native bidi scalar items preserve source-free objects and owning storage" {
    const allocator = std.testing.allocator;
    var scalars = [_]Scalar{
        .{ .codepoint = 'a', .byte_start = 0, .byte_len = 1 },
        .{ .codepoint = object, .byte_start = 1, .byte_len = 0 },
        .{ .codepoint = 0x5d0, .byte_start = 1, .byte_len = 2 },
        .{ .codepoint = 0x5d1, .byte_start = 3, .byte_len = 2 },
        .{ .codepoint = object, .byte_start = 5, .byte_len = 0 },
    };
    var native = try bidi.resolveScalars(allocator, &scalars, 5, .auto);
    defer native.deinit();
    var literal = try bidi.resolve(allocator, "a\u{fffc}אב\u{fffc}", .auto);
    defer literal.deinit();
    try std.testing.expect(!native.hasVirtualControls());
    try std.testing.expectEqualDeep(@as([]const Scalar, &scalars), native.scalars);
    try std.testing.expectEqualSlices(bidi.Class, literal.classes, native.classes);
    try std.testing.expectEqualSlices(u8, literal.levels, native.levels);
    try std.testing.expectEqual(@as(?usize, 1), native.scalarIndexForByte(1));
    try std.testing.expectEqual(@as(?usize, 4), native.scalarIndexForByte(5));
    const order = try native.fullVisualOrder(allocator);
    defer allocator.free(order);
    const expected_order = try literal.fullVisualOrder(allocator);
    defer allocator.free(expected_order);
    try std.testing.expectEqualSlices(usize, expected_order, order);
    for (native.classes, native.scalars) |class, scalar| {
        try std.testing.expectEqual(bidi.classForCodepoint(scalar.codepoint), class);
    }
    scalars[1].codepoint = 'x';
    try std.testing.expectEqual(object, native.scalars[1].codepoint);
}

test "native bidi ranges match every explicit formatting mode with neutral objects" {
    const scalars = [_]Scalar{
        .{ .codepoint = 'a', .byte_start = 0, .byte_len = 1 },
        .{ .codepoint = object, .byte_start = 1, .byte_len = 0 },
        .{ .codepoint = 0x5d0, .byte_start = 1, .byte_len = 2 },
        .{ .codepoint = 0x5d1, .byte_start = 3, .byte_len = 2 },
        .{ .codepoint = object, .byte_start = 5, .byte_len = 0 },
    };
    const cases = [_]struct { mode: bidi.RangeMode, literal: []const u8 }{
        .{ .mode = .ltr_embedding, .literal = "a\u{202a}\u{fffc}אב\u{fffc}\u{202c}" },
        .{ .mode = .rtl_embedding, .literal = "a\u{202b}\u{fffc}אב\u{fffc}\u{202c}" },
        .{ .mode = .ltr_override, .literal = "a\u{202d}\u{fffc}אב\u{fffc}\u{202c}" },
        .{ .mode = .rtl_override, .literal = "a\u{202e}\u{fffc}אב\u{fffc}\u{202c}" },
        .{ .mode = .ltr_isolate, .literal = "a\u{2066}\u{fffc}אב\u{fffc}\u{2069}" },
        .{ .mode = .rtl_isolate, .literal = "a\u{2067}\u{fffc}אב\u{fffc}\u{2069}" },
        .{ .mode = .first_strong_isolate, .literal = "a\u{2068}\u{fffc}אב\u{fffc}\u{2069}" },
    };
    for (cases) |case| {
        for ([_]bidi.BaseDirection{ .ltr, .rtl, .auto }) |base| {
            try expectNativeOracle(&scalars, 5, base, &.{.{
                .byte_start = 1,
                .byte_len = 4,
                .modes = &.{case.mode},
            }}, case.literal, &.{ 0, 2, 3, 4, 5 }, &.{
                .{ .source_end = 5, .literal_end = 7 },
                .{ .source_end = 1, .literal_end = 1 },
                .{ .source_start = 1, .source_end = 5, .literal_start = 1, .literal_end = 7 },
                .{ .source_start = 2, .source_end = 5, .literal_start = 3, .literal_end = 7 },
            });
        }
    }
    try expectNativeOracle(&scalars, 5, .rtl, &.{.{
        .byte_start = 1,
        .byte_len = 4,
        .modes = &.{ .rtl_isolate, .ltr_override },
    }}, "a\u{2067}\u{202d}\u{fffc}אב\u{fffc}\u{202c}\u{2069}", &.{ 0, 3, 4, 5, 6 }, &.{
        .{ .source_end = 5, .literal_end = 9 },
        .{ .source_start = 1, .source_end = 5, .literal_start = 1, .literal_end = 9 },
    });
}

test "native bidi adjacent ranges own repeated anchors and terminal objects" {
    const scalars = [_]Scalar{
        .{ .codepoint = object, .byte_start = 0, .byte_len = 0 },
        .{ .codepoint = 'a', .byte_start = 0, .byte_len = 1 },
        .{ .codepoint = object, .byte_start = 1, .byte_len = 0 },
        .{ .codepoint = object, .byte_start = 1, .byte_len = 0 },
        .{ .codepoint = 0x5d0, .byte_start = 1, .byte_len = 2 },
        .{ .codepoint = 0x5d1, .byte_start = 3, .byte_len = 2 },
        .{ .codepoint = ' ', .byte_start = 5, .byte_len = 1 },
        .{ .codepoint = object, .byte_start = 6, .byte_len = 0 },
        .{ .codepoint = object, .byte_start = 6, .byte_len = 0 },
    };
    try expectNativeOracle(&scalars, 6, .ltr, &.{
        .{ .byte_start = 0, .byte_len = 1, .modes = &.{.ltr_isolate} },
        .{ .byte_start = 1, .byte_len = 5, .modes = &.{.rtl_isolate} },
    }, "\u{2066}\u{fffc}a\u{2069}\u{2067}\u{fffc}\u{fffc}אב \u{fffc}\u{fffc}\u{2069}", &.{ 1, 2, 5, 6, 7, 8, 9, 10, 11 }, &.{
        .{ .source_end = 9, .literal_end = 13 },
        .{ .source_end = 2, .literal_end = 4 },
        .{ .source_start = 2, .source_end = 9, .literal_start = 4, .literal_end = 13 },
        .{ .source_end = 3, .literal_end = 6 },
        .{ .source_start = 3, .source_end = 9, .literal_start = 6, .literal_end = 13 },
        .{ .source_end = 7, .literal_end = 10 },
        .{ .source_start = 7, .source_end = 9, .literal_start = 10, .literal_end = 13 },
        .{ .source_start = 2, .source_end = 2, .literal_start = 4, .literal_end = 4 },
    });
    // A non-EOF end closes before the object at byte 1, even when no later
    // range opens there. The object belongs to the outer paragraph direction.
    try expectNativeOracle(&scalars, 6, .rtl, &.{.{
        .byte_start = 0,
        .byte_len = 1,
        .modes = &.{.ltr_override},
    }}, "\u{202d}\u{fffc}a\u{202c}\u{fffc}\u{fffc}אב \u{fffc}\u{fffc}", &.{ 1, 2, 4, 5, 6, 7, 8, 9, 10 }, &.{
        .{ .source_end = 9, .literal_end = 11 },
        .{ .source_end = 2, .literal_end = 4 },
        .{ .source_start = 2, .source_end = 9, .literal_start = 4, .literal_end = 11 },
    });
}

test "native bidi object-only and EOF ranges retain zero-byte scalar items" {
    const allocator = std.testing.allocator;
    for ([_]bidi.BaseDirection{ .ltr, .rtl, .auto }) |base| {
        var empty = try bidi.resolveScalars(allocator, &.{}, 0, base);
        defer empty.deinit();
        try std.testing.expectEqual(@as(usize, 0), empty.scalars.len);
        try std.testing.expectEqual(@as(u8, if (base == .rtl) 1 else 0), empty.base_level);
        var no_ranges = try bidi.resolveScalarsWithRanges(allocator, &.{}, 0, base, &.{});
        defer no_ranges.deinit();
        try std.testing.expect(!no_ranges.hasVirtualControls());
    }
    const objects = [_]Scalar{
        .{ .codepoint = object, .byte_start = 0, .byte_len = 0 },
        .{ .codepoint = object, .byte_start = 0, .byte_len = 0 },
    };
    try expectNativeOracle(&objects, 0, .ltr, &.{.{
        .byte_start = 0,
        .byte_len = 0,
        .modes = &.{.rtl_override},
    }}, "\u{202e}\u{fffc}\u{fffc}\u{202c}", &.{ 1, 2 }, &.{
        .{ .source_end = 2, .literal_end = 4 },
        .{ .source_end = 1, .literal_end = 2 },
        .{ .source_start = 1, .source_end = 2, .literal_start = 2, .literal_end = 4 },
        .{ .source_start = 2, .source_end = 2, .literal_start = 4, .literal_end = 4 },
    });
    const eof = [_]Scalar{
        .{ .codepoint = 'a', .byte_start = 0, .byte_len = 1 },
        .{ .codepoint = object, .byte_start = 1, .byte_len = 0 },
        .{ .codepoint = object, .byte_start = 1, .byte_len = 0 },
    };
    try expectNativeOracle(&eof, 1, .ltr, &.{.{
        .byte_start = 1,
        .byte_len = 0,
        .modes = &.{.rtl_isolate},
    }}, "a\u{2067}\u{fffc}\u{fffc}\u{2069}", &.{ 0, 2, 3 }, &.{
        .{ .source_end = 3, .literal_end = 5 },
        .{ .source_end = 1, .literal_end = 1 },
        .{ .source_start = 1, .source_end = 3, .literal_start = 1, .literal_end = 5 },
    });
}

test "native bidi real replacement markers and X9 scalars keep authored spans" {
    const scalars = [_]Scalar{
        .{ .codepoint = 'a', .byte_start = 0, .byte_len = 1 },
        .{ .codepoint = object, .byte_start = 1, .byte_len = 3 },
        .{ .codepoint = object, .byte_start = 4, .byte_len = 0 },
        .{ .codepoint = 0xad, .byte_start = 4, .byte_len = 2 },
        .{ .codepoint = 0x5d0, .byte_start = 6, .byte_len = 2 },
    };
    try expectNativeOracle(&scalars, 8, .rtl, &.{.{
        .byte_start = 1,
        .byte_len = 7,
        .modes = &.{.ltr_isolate},
    }}, "a\u{2066}\u{fffc}\u{fffc}\u{00ad}א\u{2069}", &.{ 0, 2, 3, 4, 5 }, &.{
        .{ .source_end = 5, .literal_end = 7 },
        .{ .source_end = 5, .literal_end = 7, .retained = 3 },
        .{ .source_start = 2, .source_end = 5, .literal_start = 3, .literal_end = 7, .retained = 3 },
    });
    const allocator = std.testing.allocator;
    var real = try bidi.resolveWithRanges(allocator, "a\u{fffc}\u{00ad}א", .rtl, &.{.{
        .byte_start = 1,
        .byte_len = 7,
        .modes = &.{.ltr_isolate},
    }});
    defer real.deinit();
    try std.testing.expectEqual(@as(u3, 3), real.scalars[1].byte_len);
    try std.testing.expectEqual(@as(usize, 4), real.scalars.len);
}

test "native bidi ranges reopen after a paragraph separator before terminal objects" {
    const scalars = [_]Scalar{
        .{ .codepoint = 'x', .byte_start = 0, .byte_len = 1 },
        .{ .codepoint = '\n', .byte_start = 1, .byte_len = 1 },
        .{ .codepoint = object, .byte_start = 2, .byte_len = 0 },
        .{ .codepoint = 0x5d0, .byte_start = 2, .byte_len = 2 },
    };
    try expectNativeOracle(&scalars, 4, .ltr, &.{.{
        .byte_start = 0,
        .byte_len = 4,
        .modes = &.{.rtl_isolate},
    }}, "\u{2067}x\n\u{2069}\u{2067}\u{fffc}א\u{2069}", &.{ 1, 2, 5, 6 }, &.{
        .{ .source_end = 4, .literal_end = 8 },
        .{ .source_end = 2, .literal_end = 4 },
        .{ .source_start = 2, .source_end = 4, .literal_start = 4, .literal_end = 8 },
    });
}

test "native bidi input rejects incomplete overlapping and invalid scalar spans" {
    const allocator = std.testing.allocator;
    const invalid_spans = [_]struct { scalars: []const Scalar, source_len: usize }{
        .{ .scalars = &.{}, .source_len = 1 },
        .{ .scalars = &.{.{ .codepoint = 'a', .byte_start = 1, .byte_len = 1 }}, .source_len = 2 },
        .{ .scalars = &.{.{ .codepoint = 'a', .byte_start = 0, .byte_len = 1 }}, .source_len = 2 },
        .{ .scalars = &.{.{ .codepoint = 'a', .byte_start = 0, .byte_len = 2 }}, .source_len = 1 },
        .{ .scalars = &.{.{ .codepoint = object, .byte_start = 1, .byte_len = 0 }}, .source_len = 0 },
        .{ .scalars = &.{ .{ .codepoint = 'a', .byte_start = 0, .byte_len = 1 }, .{ .codepoint = object, .byte_start = 0, .byte_len = 0 } }, .source_len = 1 },
        .{ .scalars = &.{ .{ .codepoint = 'a', .byte_start = 0, .byte_len = 1 }, .{ .codepoint = 'b', .byte_start = 2, .byte_len = 1 } }, .source_len = 3 },
        .{ .scalars = &.{.{ .codepoint = 'a', .byte_start = std.math.maxInt(usize), .byte_len = 1 }}, .source_len = std.math.maxInt(usize) },
    };
    for (invalid_spans) |case| {
        try std.testing.expectError(error.InvalidSourceMapping, bidi.resolveScalars(allocator, case.scalars, case.source_len, .ltr));
        try std.testing.expectError(error.InvalidSourceMapping, bidi.resolveScalarsWithRanges(allocator, case.scalars, case.source_len, .ltr, &.{}));
    }
    for ([_]u21{ 0xd800, 0x110000 }) |codepoint| {
        try std.testing.expectError(error.InvalidScalar, bidi.resolveScalars(allocator, &.{.{ .codepoint = codepoint, .byte_start = 0, .byte_len = 1 }}, 1, .ltr));
    }
    try std.testing.expectError(error.InvalidSourceMapping, bidi.resolveScalars(allocator, &.{.{ .codepoint = 'a', .byte_start = 0, .byte_len = 0 }}, 0, .ltr));
}

test "native bidi ranges reject invalid boundaries and overlapping scalar intervals" {
    const allocator = std.testing.allocator;
    const scalars = [_]Scalar{
        .{ .codepoint = 0x5d0, .byte_start = 0, .byte_len = 2 },
        .{ .codepoint = object, .byte_start = 2, .byte_len = 0 },
        .{ .codepoint = 'x', .byte_start = 2, .byte_len = 1 },
        .{ .codepoint = object, .byte_start = 3, .byte_len = 0 },
    };
    const invalid_ranges = [_][]const bidi.Range{
        &.{.{ .byte_start = 1, .byte_len = 1, .modes = &.{.ltr_isolate} }},
        &.{.{ .byte_start = 0, .byte_len = 1, .modes = &.{.ltr_isolate} }},
        &.{.{ .byte_start = 0, .byte_len = 0, .modes = &.{.ltr_isolate} }},
        &.{.{ .byte_start = 2, .byte_len = 0, .modes = &.{.ltr_isolate} }},
        &.{.{ .byte_start = 4, .byte_len = 0, .modes = &.{.ltr_isolate} }},
        &.{.{ .byte_start = 0, .byte_len = 3, .modes = &.{} }},
        &.{.{ .byte_start = 0, .byte_len = 4, .modes = &.{.ltr_isolate} }},
        &.{.{ .byte_start = 2, .byte_len = std.math.maxInt(usize), .modes = &.{.ltr_isolate} }},
        &.{ .{ .byte_start = 0, .byte_len = 3, .modes = &.{.ltr_isolate} }, .{ .byte_start = 2, .byte_len = 1, .modes = &.{.rtl_isolate} } },
        &.{ .{ .byte_start = 0, .byte_len = 3, .modes = &.{.ltr_isolate} }, .{ .byte_start = 3, .byte_len = 0, .modes = &.{.rtl_isolate} } },
        &.{ .{ .byte_start = 3, .byte_len = 0, .modes = &.{.ltr_isolate} }, .{ .byte_start = 3, .byte_len = 0, .modes = &.{.rtl_isolate} } },
    };
    for (invalid_ranges) |ranges| {
        try std.testing.expectError(error.InvalidBidiRange, bidi.resolveScalarsWithRanges(allocator, &scalars, 3, .ltr, ranges));
    }
    try std.testing.expectError(error.InvalidBidiRange, bidi.resolveScalarsWithRanges(allocator, &.{}, 0, .ltr, &.{.{ .byte_start = 0, .byte_len = 0, .modes = &.{.rtl_isolate} }}));
    try std.testing.expectError(error.InvalidBidiRange, bidi.resolveWithRanges(allocator, "", .ltr, &.{.{ .byte_start = 0, .byte_len = 0, .modes = &.{.rtl_isolate} }}));
}

test "native bidi paragraphs and range projections release ownership on allocation failure" {
    const scalars = [_]Scalar{
        .{ .codepoint = 'a', .byte_start = 0, .byte_len = 1 },
        .{ .codepoint = object, .byte_start = 1, .byte_len = 0 },
        .{ .codepoint = 0x5d0, .byte_start = 1, .byte_len = 2 },
        .{ .codepoint = object, .byte_start = 3, .byte_len = 0 },
    };
    try std.testing.checkAllAllocationFailures(std.testing.allocator, struct {
        fn exercise(allocator: std.mem.Allocator, source: []const Scalar) !void {
            var plain = try bidi.resolveScalars(allocator, source, 3, .rtl);
            defer plain.deinit();
            var ranged = try bidi.resolveScalarsWithRanges(allocator, source, 3, .ltr, &.{.{
                .byte_start = 1,
                .byte_len = 2,
                .modes = &.{ .rtl_isolate, .ltr_override },
            }});
            defer ranged.deinit();
            const order = try ranged.fullVisualOrder(allocator);
            defer allocator.free(order);
            try std.testing.expectEqual(@as(usize, source.len), order.len);
            const levels = try ranged.lineLevels(allocator, 1, source.len);
            defer allocator.free(levels);
            try std.testing.expectEqual(@as(usize, source.len - 1), levels.len);
            var borrowed = ranged.borrowed();
            borrowed.deinit();
            try std.testing.expectEqualDeep(source, ranged.scalars);
        }
    }.exercise, .{@as([]const Scalar, &scalars)});
}

const OracleLine = struct {
    source_start: usize = 0,
    source_end: usize,
    literal_start: usize = 0,
    literal_end: usize,
    retained: ?usize = null,
};

fn expectNativeOracle(
    scalars: []const Scalar,
    source_len: usize,
    base: bidi.BaseDirection,
    ranges: []const bidi.Range,
    literal_text: []const u8,
    source_to_literal: []const usize,
    lines: []const OracleLine,
) !void {
    const allocator = std.testing.allocator;
    var native = try bidi.resolveScalarsWithRanges(allocator, scalars, source_len, base, ranges);
    defer native.deinit();
    var literal = try bidi.resolve(allocator, literal_text, base);
    defer literal.deinit();
    try std.testing.expect(native.hasVirtualControls());
    try std.testing.expectEqualDeep(scalars, native.scalars);
    try std.testing.expectEqual(literal.base_level, native.base_level);
    try std.testing.expectEqual(scalars.len, source_to_literal.len);
    for (source_to_literal, 0..) |literal_index, source_index| {
        try std.testing.expectEqual(scalars[source_index].codepoint, literal.scalars[literal_index].codepoint);
        try std.testing.expectEqual(literal.classes[literal_index], native.classes[source_index]);
        try std.testing.expectEqual(literal.levels[literal_index], native.levels[source_index]);
    }

    var levels = std.ArrayList(u8).empty;
    defer levels.deinit(allocator);
    var order = std.ArrayList(usize).empty;
    defer order.deinit(allocator);
    var expected_levels = std.ArrayList(u8).empty;
    defer expected_levels.deinit(allocator);
    var expected_order = std.ArrayList(usize).empty;
    defer expected_order.deinit(allocator);
    for (lines) |line| {
        const retained: []const usize = if (line.retained) |index| &.{index} else &.{};
        const literal_retained: []const usize = if (line.retained) |index| &.{source_to_literal[index]} else &.{};
        try literal.visualOrderAndLevelsRetaining(allocator, line.literal_start, line.literal_end, literal_retained, &levels, &order);
        expected_levels.clearRetainingCapacity();
        for (source_to_literal[line.source_start..line.source_end]) |index| {
            try expected_levels.append(allocator, levels.items[index - line.literal_start]);
        }
        expected_order.clearRetainingCapacity();
        for (order.items) |index| {
            const source_index = std.mem.indexOfScalar(usize, source_to_literal, index) orelse continue;
            try expected_order.append(allocator, source_index);
        }
        try native.visualOrderAndLevelsRetaining(allocator, line.source_start, line.source_end, retained, &levels, &order);
        try std.testing.expectEqualSlices(u8, expected_levels.items, levels.items);
        try std.testing.expectEqualSlices(usize, expected_order.items, order.items);
        const line_levels = try native.lineLevelsRetaining(allocator, line.source_start, line.source_end, retained);
        defer allocator.free(line_levels);
        try std.testing.expectEqualSlices(u8, expected_levels.items, line_levels);
    }
}
