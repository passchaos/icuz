// Focused IDNA benchmark for optimization work. The full harness lives in
// bench.zig; this entry point times ToASCII and ToUnicode alone so a change
// can be measured and profiled without the rest of the suite.
const std = @import("std");
const icuz = @import("icuz");

var sink: u64 = 0;

fn now() u64 {
    var ts: std.c.timespec = undefined;
    if (std.c.clock_gettime(.MONOTONIC, &ts) != 0) unreachable;
    return @as(u64, @intCast(ts.sec)) * 1_000_000_000 +
        @as(u64, @intCast(ts.nsec));
}

const domains = [_][]const u8{
    "example.com",
    "m\u{00fc}nchen.de",
    "\u{4f8b}\u{3048}.\u{30c6}\u{30b9}\u{30c8}",
    "\u{03c0}\u{03b1}\u{03c1}\u{03ac}\u{03b4}\u{03b5}\u{03b9}\u{03b3}\u{03bc}\u{03b1}.\u{03b4}\u{03bf}\u{03ba}\u{03b9}\u{03bc}\u{03ae}",
    "\u{09ac}\u{09be}\u{0982}\u{09b2}\u{09be}.\u{09ad}\u{09be}\u{09b0}\u{09a4}",
    "xn--mnchen-3ya.de",
    "\u{043f}\u{0440}\u{0435}\u{0437}\u{0438}\u{0434}\u{0435}\u{043d}\u{0442}.\u{0440}\u{0444}",
    "\u{65e5}\u{672c}\u{8a9e}.jp",
};

fn benchInto(name: []const u8, ascii: bool, allocator: std.mem.Allocator) void {
    var buffer = std.ArrayList(u8).empty;
    defer buffer.deinit(allocator);
    buffer.ensureTotalCapacity(allocator, 1024) catch unreachable;
    const rounds: usize = 2000;
    var best: u64 = std.math.maxInt(u64);
    for (0..5) |_| {
        const start = now();
        for (0..rounds) |_| {
            for (domains) |domain| {
                buffer.clearRetainingCapacity();
                const result = if (ascii)
                    icuz.idna.toAsciiInto(allocator, domain, .{}, &buffer)
                else
                    icuz.idna.toUnicodeInto(allocator, domain, .{}, &buffer);
                const value = result catch unreachable;
                sink +%= value.text.len;
            }
        }
        const elapsed: u64 = @intCast(now() - start);
        if (elapsed < best) best = elapsed;
    }
    const per_op = @as(f64, @floatFromInt(best)) /
        @as(f64, @floatFromInt(rounds * domains.len));
    std.debug.print("{s:<24} {d:9.3} ns/domain\n", .{ name, per_op });
}

fn bench(name: []const u8, ascii: bool, allocator: std.mem.Allocator) void {
    const rounds: usize = 2000;
    var best: u64 = std.math.maxInt(u64);
    for (0..5) |_| {
        const start = now();
        for (0..rounds) |_| {
            for (domains) |domain| {
                const result = if (ascii)
                    icuz.idna.toAsciiResultAlloc(allocator, domain, .{})
                else
                    icuz.idna.toUnicodeResultAlloc(allocator, domain, .{});
                const value = result catch unreachable;
                sink +%= value.text.len;
                allocator.free(value.text);
            }
        }
        const elapsed: u64 = @intCast(now() - start);
        if (elapsed < best) best = elapsed;
    }
    const per_op = @as(f64, @floatFromInt(best)) /
        @as(f64, @floatFromInt(rounds * domains.len));
    std.debug.print("{s:<20} {d:9.3} ns/domain\n", .{ name, per_op });
}

pub fn main(init: std.process.Init.Minimal) !void {
    const allocator = std.heap.smp_allocator;
    var args = try std.process.Args.Iterator.initAllocator(init.args, allocator);
    defer args.deinit();
    _ = args.skip();
    const filter = args.next() orelse "";
    if (filter.len == 0 or std.mem.eql(u8, filter, "ascii")) {
        bench("idna toASCII", true, allocator);
        benchInto("idna toASCII (into)", true, allocator);
    }
    if (filter.len == 0 or std.mem.eql(u8, filter, "unicode")) {
        bench("idna toUnicode", false, allocator);
        benchInto("idna toUnicode (into)", false, allocator);
    }
    std.mem.doNotOptimizeAway(sink);
}
