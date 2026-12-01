// Focused charset conversion benchmark for optimization work. The full
// harness lives in bench.zig; this entry point times the DBCS rows alone so a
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
    std.debug.print("{s:<32} {d:8.3} ns/B {d:9.1} MB/s\n", .{
        name,
        per_byte,
        @as(f64, @floatFromInt(bytes)) * 1000.0 /
            @as(f64, @floatFromInt(nanos)),
    });
}

const japanese_text = "こんにちは世界。日本語の文字コード変換。" ** 8;
const accents_text = "café naïve Straße Ångström Böttger Überlingen ÄÖÜ äöü " ** 8;
const chinese_text = "中华人民共和国中文编码转换基准测试。" ** 8;
const korean_text = "안녕하세요 세계 한국어 인코딩 변환 " ** 8;

fn benchConvertInto(
    name: []const u8,
    text: []const u8,
    from: icuz.charset.Encoding,
    to: icuz.charset.Encoding,
    allocator: std.mem.Allocator,
) void {
    var output = std.ArrayList(u8).empty;
    defer output.deinit(allocator);
    output.ensureTotalCapacity(allocator, text.len * 2 + 32) catch unreachable;
    const rounds: usize = 2000;
    var best: u64 = std.math.maxInt(u64);
    for (0..5) |_| {
        const start = now();
        for (0..rounds) |_| {
            output.clearRetainingCapacity();
            icuz.charset.convertInto(
                allocator,
                text,
                from,
                to,
                &output,
                .{},
            ) catch unreachable;
            sink +%= output.items.len;
        }
        const elapsed: u64 = @intCast(now() - start);
        if (elapsed < best) best = elapsed;
    }
    report(name, rounds * text.len, best);
}

fn benchConvert(
    name: []const u8,
    text: []const u8,
    from: icuz.charset.Encoding,
    to: icuz.charset.Encoding,
    allocator: std.mem.Allocator,
) void {
    const rounds: usize = 2000;
    var best: u64 = std.math.maxInt(u64);
    for (0..5) |_| {
        const start = now();
        for (0..rounds) |_| {
            const converted = icuz.charset.convertAlloc(
                allocator,
                text,
                from,
                to,
                .{},
            ) catch unreachable;
            sink +%= converted.len;
            allocator.free(converted);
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
    if (filter.len == 0 or std.mem.eql(u8, filter, "shift_jis")) {
        benchConvert(
            "UTF-8 -> Shift_JIS Japanese",
            japanese_text,
            .utf8,
            .shift_jis,
            allocator,
        );
        benchConvertInto(
            "UTF-8 -> Shift_JIS Japanese (into)",
            japanese_text,
            .utf8,
            .shift_jis,
            allocator,
        );
    }
    if (filter.len == 0 or std.mem.eql(u8, filter, "gbk")) {
        benchConvert(
            "UTF-8 -> GBK Chinese",
            chinese_text,
            .utf8,
            .gbk,
            allocator,
        );
        const gbk = icuz.charset.convertAlloc(
            allocator,
            chinese_text,
            .utf8,
            .gbk,
            .{},
        ) catch unreachable;
        defer allocator.free(gbk);
        benchConvert("GBK -> UTF-8 Chinese", gbk, .gbk, .utf8, allocator);
        benchConvertInto("GBK -> UTF-8 Chinese (into)", gbk, .gbk, .utf8, allocator);
    }
    if (filter.len == 0 or std.mem.eql(u8, filter, "accents")) {
        benchConvert(
            "UTF-8 -> windows-1252 accents",
            accents_text,
            .utf8,
            .windows_1252,
            allocator,
        );
        benchConvertInto(
            "UTF-8 -> windows-1252 accents (into)",
            accents_text,
            .utf8,
            .windows_1252,
            allocator,
        );
    }
    if (filter.len == 0 or std.mem.eql(u8, filter, "euc_kr")) {
        benchConvert(
            "UTF-8 -> EUC-KR Korean",
            korean_text,
            .utf8,
            .euc_kr,
            allocator,
        );
        benchConvertInto(
            "UTF-8 -> EUC-KR Korean (into)",
            korean_text,
            .utf8,
            .euc_kr,
            allocator,
        );
    }
    std.mem.doNotOptimizeAway(sink);
}
