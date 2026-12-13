//! Literal-control oracles for attributed bidi line projection.

const std = @import("std");
const bidi = @import("paragraph.zig");

const BaseDirection = bidi.BaseDirection;
const Range = bidi.Range;
const resolve = bidi.resolve;
const resolveWithRanges = bidi.resolveWithRanges;

test "attributed bidi isolates match literal control visual order" {
    try expectAttributedLineOracle("xאב", .ltr, &.{.{
        .byte_start = 0,
        .byte_len = 1,
        .modes = &.{.ltr_isolate},
    }}, "\u{2066}x\u{2069}אב", &.{ 1, 3, 4 }, .{ .source_end = 3, .literal_end = 5 });
    try expectAttributedLineOracle("xY", .rtl, &.{.{
        .byte_start = 0,
        .byte_len = 1,
        .modes = &.{.ltr_isolate},
    }}, "\u{2066}x\u{2069}Y", &.{ 1, 3 }, .{ .source_end = 2, .literal_end = 4 });
}

test "attributed bidi UTF-8 reorder projects virtual controls but keeps real X9 text" {
    const cases = [_]struct { text: []const u8, literal: []const u8, base: BaseDirection }{
        .{ .text = "xאב", .literal = "\u{2066}x\u{2069}אב", .base = .ltr },
        .{ .text = "xY\u{00ad}", .literal = "\u{2066}x\u{2069}Y\u{00ad}", .base = .rtl },
    };
    const allocator = std.testing.allocator;
    for (cases) |case| {
        var attributed = try resolveWithRanges(allocator, case.text, case.base, &.{.{
            .byte_start = 0,
            .byte_len = 1,
            .modes = &.{.ltr_isolate},
        }});
        defer attributed.deinit();
        var literal = try resolve(allocator, case.literal, case.base);
        defer literal.deinit();
        for ([_]bool{ false, true }) |reverse| {
            const expected = try literal.reorderAlloc(allocator, case.literal, .{ .remove_controls = true, .output_reverse = reverse });
            defer allocator.free(expected);
            const actual = try attributed.reorderAlloc(allocator, case.text, .{ .output_reverse = reverse });
            defer allocator.free(actual);
            try std.testing.expectEqualStrings(expected, actual);
        }
    }
}

test "attributed bidi isolate line cuts match literal controls" {
    const lines = [_]OracleLine{
        .{ .source_end = 2, .literal_end = 3 },
        .{ .source_start = 2, .source_end = 5, .literal_start = 3, .literal_end = 7 },
        .{ .source_end = 3, .literal_end = 5 },
        .{ .source_start = 3, .source_end = 5, .literal_start = 5, .literal_end = 7 },
        .{ .source_start = 3, .source_end = 3, .literal_start = 5, .literal_end = 5 },
    };
    for (lines) |line| {
        try expectAttributedLineOracle("x yאב", .ltr, &.{.{
            .byte_start = 0,
            .byte_len = 3,
            .modes = &.{.ltr_isolate},
        }}, "\u{2066}x y\u{2069}אב", &.{ 1, 2, 3, 5, 6 }, line);
    }

    const adjacent = [_]Range{
        .{ .byte_start = 0, .byte_len = 2, .modes = &.{.ltr_isolate} },
        .{ .byte_start = 2, .byte_len = "אב".len, .modes = &.{.rtl_isolate} },
    };
    const adjacent_lines = [_]OracleLine{
        .{ .source_end = 2, .literal_end = 4 },
        .{ .source_start = 2, .source_end = 4, .literal_start = 4, .literal_end = 8 },
    };
    for (adjacent_lines) |line| {
        try expectAttributedLineOracle("abאב", .ltr, &adjacent, "\u{2066}ab\u{2069}\u{2067}אב\u{2069}", &.{ 1, 2, 5, 6 }, line);
    }
}

test "attributed bidi line retains real X9 scalars in literal control order" {
    const lines = [_]OracleLine{
        .{ .source_end = 3, .literal_end = 5 },
        .{ .source_end = 3, .literal_end = 5, .retained = 1 },
        .{ .source_start = 1, .source_end = 3, .literal_start = 1, .literal_end = 5, .retained = 1 },
    };
    for (lines) |line| {
        try expectAttributedLineOracle("Y\u{00ad}x", .rtl, &.{.{
            .byte_start = 1,
            .byte_len = "\u{00ad}x".len,
            .modes = &.{.ltr_isolate},
        }}, "Y\u{2066}\u{00ad}x\u{2069}", &.{ 0, 2, 3 }, line);
    }
}

test "attributed bidi projection releases ownership on allocation failure" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, struct {
        fn exercise(allocator: std.mem.Allocator) !void {
            var paragraph = try resolveWithRanges(allocator, "xאב", .ltr, &.{.{
                .byte_start = 0,
                .byte_len = 1,
                .modes = &.{.ltr_isolate},
            }});
            defer paragraph.deinit();
            const order = try paragraph.fullVisualOrder(allocator);
            defer allocator.free(order);
            try std.testing.expectEqualSlices(usize, &.{ 0, 2, 1 }, order);
            const text = try paragraph.reorderAlloc(allocator, "xאב", .{});
            defer allocator.free(text);
            try std.testing.expectEqualStrings("xבא", text);
        }
    }.exercise, .{});
}

const OracleLine = struct {
    source_start: usize = 0,
    source_end: usize,
    literal_start: usize = 0,
    literal_end: usize,
    retained: ?usize = null,
};

fn expectAttributedLineOracle(
    text: []const u8,
    base: BaseDirection,
    ranges: []const Range,
    literal_text: []const u8,
    source_to_literal: []const usize,
    line: OracleLine,
) !void {
    const allocator = std.testing.allocator;
    var ranged = try resolveWithRanges(allocator, text, base, ranges);
    defer ranged.deinit();
    var source = try resolve(allocator, text, base);
    defer source.deinit();
    try std.testing.expect(ranged.hasVirtualControls());
    try std.testing.expect(!source.hasVirtualControls());
    try std.testing.expectEqualDeep(source.scalars, ranged.scalars);
    var literal = try resolve(allocator, literal_text, base);
    defer literal.deinit();

    const retained: []const usize = if (line.retained) |index| &.{index} else &.{};
    const literal_retained: []const usize = if (line.retained) |index| &.{source_to_literal[index]} else &.{};
    var levels = std.ArrayList(u8).empty;
    defer levels.deinit(allocator);
    var order = std.ArrayList(usize).empty;
    defer order.deinit(allocator);
    try literal.visualOrderAndLevelsRetaining(allocator, line.literal_start, line.literal_end, literal_retained, &levels, &order);
    var projected_levels = std.ArrayList(u8).empty;
    defer projected_levels.deinit(allocator);
    for (source_to_literal[line.source_start..line.source_end]) |index| {
        try projected_levels.append(allocator, levels.items[index - line.literal_start]);
    }
    var projected_order = std.ArrayList(usize).empty;
    defer projected_order.deinit(allocator);
    for (order.items) |index| {
        const source_index = std.mem.indexOfScalar(usize, source_to_literal, index) orelse continue;
        try projected_order.append(allocator, source_index);
    }

    var borrowed = ranged.borrowed();
    defer borrowed.deinit();
    try borrowed.visualOrderAndLevelsRetaining(allocator, line.source_start, line.source_end, retained, &levels, &order);
    try std.testing.expectEqualSlices(u8, projected_levels.items, levels.items);
    try std.testing.expectEqualSlices(usize, projected_order.items, order.items);
    const retained_levels = try ranged.lineLevelsRetaining(allocator, line.source_start, line.source_end, retained);
    defer allocator.free(retained_levels);
    try std.testing.expectEqualSlices(u8, projected_levels.items, retained_levels);
    if (retained.len == 0) {
        try ranged.lineLevelsInto(allocator, line.source_start, line.source_end, &levels);
        try std.testing.expectEqualSlices(u8, projected_levels.items, levels.items);
    }
}
