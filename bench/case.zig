// Focused UTF-16 case mapping benchmark for optimization work. The full
// harness lives in bench.zig; this entry point times the lower and fold rows
// alone so a change can be measured and profiled without the rest of the
// suite.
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

const mixed_text = "Hello, 世界! café naïve Straße \u{1f600}\u{1f469}\u{200d}\u{1f4bb} " ++
    "e\u{0301}\u{0323} \u{05e9}\u{05dc}\u{05d5}\u{05dd} \u{0645}\u{0631}\u{062d}\u{0628}\u{0627} " ++
    "\u{0915}\u{094d}\u{0937}\u{093f} \u{1100}\u{1161}\u{11a8} text.\n";
const ascii_text =
    "The quick brown fox jumps over the lazy dog. Pack my box with five dozen liquor jugs. " ++
    "How vexingly quick daft zebras jump! 0123456789 hello_world@example.com https://example.com/path?q=1\n";
const german_text = "Böttger Mühsam Überlingen ÄÖÜ äöü Straße " ** 8;

fn bench(
    name: []const u8,
    text: []const u8,
    kind: enum { lower, fold },
    allocator: std.mem.Allocator,
) void {
    const units = std.unicode.utf8ToUtf16LeAlloc(allocator, text) catch unreachable;
    defer allocator.free(units);
    var buffer = std.ArrayList(u16).empty;
    defer buffer.deinit(allocator);
    const rounds: usize = 4000;
    var best: u64 = std.math.maxInt(u64);
    for (0..5) |_| {
        const start = now();
        for (0..rounds) |_| {
            switch (kind) {
                .lower => icuz.case.utf16.lowerInto(allocator, units, &buffer) catch unreachable,
                .fold => icuz.case.utf16.foldInto(allocator, units, &buffer) catch unreachable,
            }
            sink +%= buffer.items.len;
        }
        const elapsed: u64 = @intCast(now() - start);
        if (elapsed < best) best = elapsed;
    }
    report(name, rounds * text.len, best);
}

pub fn main(init: std.process.Init.Minimal) !void {
    const allocator = std.heap.smp_allocator;
    var args = try std.process.Args.Iterator.initAllocator(init.args, allocator);
    defer args.deinit();
    _ = args.skip();
    const filter = args.next() orelse "";
    if (filter.len == 0 or std.mem.eql(u8, filter, "mixed")) {
        bench("lower mixed (utf16)", mixed_text, .lower, allocator);
        bench("case fold mixed (utf16)", mixed_text, .fold, allocator);
    }
    if (filter.len == 0 or std.mem.eql(u8, filter, "ascii")) {
        bench("lower ASCII (utf16)", ascii_text, .lower, allocator);
        bench("case fold ASCII (utf16)", ascii_text, .fold, allocator);
    }
    if (filter.len == 0 or std.mem.eql(u8, filter, "german")) {
        bench("lower German (utf16)", german_text, .lower, allocator);
        bench("case fold German (utf16)", german_text, .fold, allocator);
    }
    std.mem.doNotOptimizeAway(sink);
}
