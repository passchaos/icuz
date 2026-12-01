// Focused Arabic shaping benchmark for optimization work. The full harness
// lives in bench.zig; this entry point times the shaping rows alone so a
// change can be measured and profiled without the rest of the suite.
const std = @import("std");
const icuz = @import("icuz");

var sink: u64 = 0;

fn now() u64 {
    var ts: std.c.timespec = undefined;
    if (std.c.clock_gettime(.MONOTONIC, &ts) != 0) unreachable;
    return @as(u64, @intCast(ts.sec)) * 1_000_000_000 +
        @as(u64, @intCast(ts.nsec));
}

fn report(name: []const u8, bytes: usize, nanos: u64) void {
    const per_byte = @as(f64, @floatFromInt(nanos)) /
        @as(f64, @floatFromInt(bytes));
    std.debug.print("{s:<28} {d:8.3} ns/B {d:9.1} MB/s\n", .{
        name,
        per_byte,
        @as(f64, @floatFromInt(bytes)) * 1000.0 /
            @as(f64, @floatFromInt(nanos)),
    });
}

const shape_texts = [_][]const u8{
    "\u{0627}\u{0644}\u{0633}\u{0644}\u{0627}\u{0645} \u{0639}\u{0644}\u{064a}\u{0643}\u{0645} \u{0648}\u{0631}\u{062d}\u{0645}\u{0629} \u{0627}\u{0644}\u{0644}\u{0647} \u{0648}\u{0628}\u{0631}\u{0643}\u{0627}\u{062a}\u{0647} ",
    "\u{0644}\u{0627} \u{0625}\u{0644}\u{0647} \u{0625}\u{0644}\u{0627} \u{0627}\u{0644}\u{0644}\u{0647} ",
};

fn benchIntoUtf16(allocator: std.mem.Allocator) void {
    var units_list: [shape_texts.len][]u16 = undefined;
    var bytes: usize = 0;
    for (shape_texts, 0..) |text, index| {
        units_list[index] = std.unicode.utf8ToUtf16LeAlloc(
            allocator,
            text,
        ) catch unreachable;
        bytes += text.len;
    }
    defer for (units_list) |units| allocator.free(units);
    var buffer = std.ArrayList(u16).empty;
    defer buffer.deinit(allocator);
    buffer.ensureTotalCapacity(allocator, 512) catch unreachable;
    const rounds: usize = 2000;
    var best: u64 = std.math.maxInt(u64);
    for (0..5) |_| {
        const start = now();
        for (0..rounds) |_| {
            for (units_list) |units| {
                buffer.clearRetainingCapacity();
                icuz.shape.shapeArabicUtf16Into(
                    allocator,
                    units,
                    .{ .letters = .shape },
                    &buffer,
                ) catch unreachable;
                sink +%= buffer.items.len;
            }
        }
        const elapsed: u64 = @intCast(now() - start);
        if (elapsed < best) best = elapsed;
    }
    report("Arabic shaping (utf16 into)", rounds * bytes, best);
}

fn benchIntoUtf8(allocator: std.mem.Allocator) void {
    var buffer = std.ArrayList(u8).empty;
    defer buffer.deinit(allocator);
    buffer.ensureTotalCapacity(allocator, 1024) catch unreachable;
    const rounds: usize = 2000;
    var bytes: usize = 0;
    for (shape_texts) |text| bytes += text.len;
    var best: u64 = std.math.maxInt(u64);
    for (0..5) |_| {
        const start = now();
        for (0..rounds) |_| {
            for (shape_texts) |text| {
                buffer.clearRetainingCapacity();
                icuz.shape.shapeArabicInto(
                    allocator,
                    text,
                    .{ .letters = .shape },
                    &buffer,
                ) catch unreachable;
                sink +%= buffer.items.len;
            }
        }
        const elapsed: u64 = @intCast(now() - start);
        if (elapsed < best) best = elapsed;
    }
    report("Arabic shaping (into)", rounds * bytes, best);
}

fn benchAllocUtf16(allocator: std.mem.Allocator) void {
    var units_list: [shape_texts.len][]u16 = undefined;
    var bytes: usize = 0;
    for (shape_texts, 0..) |text, index| {
        units_list[index] = std.unicode.utf8ToUtf16LeAlloc(
            allocator,
            text,
        ) catch unreachable;
        bytes += text.len;
    }
    defer for (units_list) |units| allocator.free(units);
    const rounds: usize = 2000;
    var best: u64 = std.math.maxInt(u64);
    for (0..5) |_| {
        const start = now();
        for (0..rounds) |_| {
            for (units_list) |units| {
                const shaped = icuz.shape.shapeArabicUtf16Alloc(
                    allocator,
                    units,
                    .{ .letters = .shape },
                ) catch unreachable;
                sink +%= shaped.len;
                allocator.free(shaped);
            }
        }
        const elapsed: u64 = @intCast(now() - start);
        if (elapsed < best) best = elapsed;
    }
    report("Arabic shaping (utf16)", rounds * bytes, best);
}

pub fn main(init: std.process.Init.Minimal) !void {
    const allocator = std.heap.smp_allocator;
    var args = try std.process.Args.Iterator.initAllocator(init.args, allocator);
    defer args.deinit();
    _ = args.skip();
    const filter = args.next() orelse "";
    if (filter.len == 0 or std.mem.eql(u8, filter, "into-utf16")) {
        benchIntoUtf16(allocator);
    }
    if (filter.len == 0 or std.mem.eql(u8, filter, "into-utf8")) {
        benchIntoUtf8(allocator);
    }
    if (filter.len == 0 or std.mem.eql(u8, filter, "alloc-utf16")) {
        benchAllocUtf16(allocator);
    }
    std.mem.doNotOptimizeAway(sink);
}
