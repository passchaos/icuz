//! UnicodeSet pattern parser: ranges, literals, escapes, `\p{...}` and
//! `\P{...}`, `[^...]`, and property selectors such as `Script=Greek` or
//! `General_Category=Lu`.
//!
//! The parser builds `Set` values through its public API; the `Set` type and
//! its range operations live in `../set.zig`.

const std = @import("std");
const set_mod = @import("../set.zig");
const Set = set_mod.Set;
const full = set_mod.full;
const fromRange = set_mod.fromRange;
const fromCategoryMask = set_mod.fromCategoryMask;
const fromMasks = set_mod.fromMasks;
const fromProperty = set_mod.fromProperty;
const fromScript = set_mod.fromScript;
const fromScriptExtensions = set_mod.fromScriptExtensions;
const Error = set_mod.Error;
const ParseOptions = set_mod.ParseOptions;
const properties = @import("../properties.zig");
const property_bitmap = @import("../properties/bits.zig");
const trie = @import("../properties/trie.zig");
const aliases = @import("../properties/aliases.zig");
const script = @import("../script/root.zig");
const script_ranges = @import("../script/set_ranges.zig");
const script_extensions = @import("../script_extensions/root.zig");
const case_mapping = @import("../case/root.zig");

pub fn parse(allocator: std.mem.Allocator, pattern: []const u8) Error!Set {
    return parseWithOptions(allocator, pattern, .{});
}

pub fn parseWithOptions(
    allocator: std.mem.Allocator,
    pattern: []const u8,
    options: ParseOptions,
) Error!Set {
    var parser = Parser{
        .allocator = allocator,
        .pattern = pattern,
        .index = 0,
        .ignore_space = options.ignore_space,
    };
    return parser.parseSet();
}

const Parser = struct {
    allocator: std.mem.Allocator,
    pattern: []const u8,
    index: usize,
    ignore_space: bool = false,

    fn parseSet(self: *Parser) Error!Set {
        if (self.index < self.pattern.len and
            self.pattern[self.index] == '\\')
        {
            return self.parsePropertyOnly();
        }
        if (self.peek() != '[') return error.InvalidPattern;
        self.index += 1;
        self.skipWhitespace();

        var negated = false;
        if (self.peek() == '^') {
            negated = true;
            self.index += 1;
            self.skipWhitespace();
        }

        var set = Set.init(self.allocator);
        errdefer set.deinit();

        while (true) {
            self.skipWhitespace();
            if (self.index >= self.pattern.len) return error.InvalidPattern;
            if (self.peek() == ']') {
                self.index += 1;
                break;
            }

            const atom = try self.parseAtom();
            switch (atom) {
                .literal => |start_codepoint| {
                    self.skipWhitespace();
                    if (self.peek() == '-' and
                        self.index + 1 < self.pattern.len and
                        self.pattern[self.index + 1] != ']')
                    {
                        self.index += 1;
                        self.skipWhitespace();
                        const end_atom = try self.parseAtom();
                        const end_codepoint = switch (end_atom) {
                            .literal => |codepoint| codepoint,
                            .set, .string => return error.InvalidPattern,
                        };
                        if (start_codepoint > end_codepoint) {
                            return error.InvalidPattern;
                        }
                        try set.addRange(start_codepoint, end_codepoint);
                    } else {
                        try set.add(start_codepoint);
                    }
                },
                .set => |owned| {
                    var owned_set = owned;
                    defer owned_set.deinit();
                    try set.unionWith(owned_set);
                },
                .string => |text| {
                    defer self.allocator.free(text);
                    try set.addString(text);
                },
            }
        }

        if (self.index != self.pattern.len) return error.InvalidPattern;
        if (negated) try set.complement();
        try set.finalize();
        return set;
    }

    fn parsePropertyOnly(self: *Parser) Error!Set {
        const atom = try self.parseAtom();
        if (self.index != self.pattern.len) return error.InvalidPattern;
        return switch (atom) {
            .literal, .string => error.InvalidPattern,
            .set => |owned| owned,
        };
    }

    const Atom = union(enum) {
        literal: u21,
        set: Set,
        string: []u8,
    };

    fn parseAtom(self: *Parser) Error!Atom {
        if (self.index >= self.pattern.len) return error.InvalidPattern;
        const byte = self.pattern[self.index];

        if (byte == '{') {
            return .{ .string = try self.parseStringAtom() };
        }

        if (byte == '\\') {
            self.index += 1;
            if (self.index >= self.pattern.len) return error.InvalidPattern;
            const escape = self.pattern[self.index];
            switch (escape) {
                'p', 'P' => return self.parseProperty(escape == 'P'),
                'u' => return .{ .literal = try self.parseHex(4) },
                'U' => return .{ .literal = try self.parseHex(8) },
                'n' => {
                    self.index += 1;
                    return .{ .literal = '\n' };
                },
                't' => {
                    self.index += 1;
                    return .{ .literal = '\t' };
                },
                'r' => {
                    self.index += 1;
                    return .{ .literal = '\r' };
                },
                else => {
                    // ICU UnicodeSet escapes any other character, so
                    // patterns such as `[-\ ]` match a literal space.
                    const escaped_length = std.unicode.utf8ByteSequenceLength(
                        escape,
                    ) catch return error.InvalidPattern;
                    if (self.index + escaped_length > self.pattern.len) {
                        return error.InvalidPattern;
                    }
                    const literal = std.unicode.utf8Decode(
                        self.pattern[self.index..][0..escaped_length],
                    ) catch return error.InvalidPattern;
                    self.index += escaped_length;
                    return .{ .literal = literal };
                },
            }
        }

        const length = std.unicode.utf8ByteSequenceLength(byte) catch
            return error.InvalidPattern;
        if (self.index + @as(usize, length) > self.pattern.len) {
            return error.InvalidPattern;
        }
        const codepoint = std.unicode.utf8Decode(
            self.pattern[self.index..][0..@as(usize, length)],
        ) catch return error.InvalidPattern;
        self.index += @as(usize, length);
        return .{ .literal = codepoint };
    }

    fn parseStringAtom(self: *Parser) Error![]u8 {
        self.index += 1; // '{'
        var buffer = std.ArrayList(u8).empty;
        errdefer buffer.deinit(self.allocator);
        while (self.index < self.pattern.len) {
            const byte = self.pattern[self.index];
            if (byte == '}') {
                self.index += 1;
                if (buffer.items.len == 0) return error.InvalidPattern;
                return buffer.toOwnedSlice(self.allocator);
            }
            if (byte == '\\') {
                self.index += 1;
                if (self.index >= self.pattern.len) return error.InvalidPattern;
                const escape = self.pattern[self.index];
                if (escape == 'u' or escape == 'U') {
                    const codepoint = try self.parseHex(
                        if (escape == 'u') 4 else 8,
                    );
                    var encoded: [4]u8 = undefined;
                    const length = std.unicode.utf8Encode(
                        codepoint,
                        &encoded,
                    ) catch return error.InvalidPattern;
                    try buffer.appendSlice(self.allocator, encoded[0..length]);
                    continue;
                }
                try buffer.append(self.allocator, escape);
                self.index += 1;
                continue;
            }
            try buffer.append(self.allocator, byte);
            self.index += 1;
        }
        return error.InvalidPattern;
    }

    fn parseHex(self: *Parser, digits: usize) Error!u21 {
        self.index += 1; // skip 'u' or 'U'
        if (self.index + digits > self.pattern.len) return error.InvalidPattern;
        const value = std.fmt.parseInt(
            u21,
            self.pattern[self.index..][0..digits],
            16,
        ) catch return error.InvalidPattern;
        self.index += digits;
        return value;
    }

    fn parseProperty(self: *Parser, negated: bool) Error!Atom {
        self.index += 1; // skip 'p' or 'P'
        if (self.peek() != '{') return error.InvalidPattern;
        self.index += 1;
        const start = self.index;
        while (self.index < self.pattern.len and
            self.pattern[self.index] != '}')
        {
            self.index += 1;
        }
        if (self.index >= self.pattern.len) return error.InvalidPattern;
        const name = self.pattern[start..self.index];
        self.index += 1; // skip '}'

        var set = try propertySet(self.allocator, name);
        if (negated) try set.complement();
        return .{ .set = set };
    }

    fn peek(self: *Parser) u8 {
        if (self.index >= self.pattern.len) return 0;
        return self.pattern[self.index];
    }

    fn skipWhitespace(self: *Parser) void {
        if (!self.ignore_space) return;
        while (self.index < self.pattern.len) {
            const length = std.unicode.utf8ByteSequenceLength(
                self.pattern[self.index],
            ) catch return;
            if (self.index + length > self.pattern.len) return;
            const codepoint = std.unicode.utf8Decode(
                self.pattern[self.index..][0..length],
            ) catch return;
            // ICU's USET_IGNORE_SPACE skips Pattern_White_Space, which also
            // covers the bidi marks U+200E/U+200F.
            const whitespace = switch (codepoint) {
                0x09...0x0d, 0x20, 0x85, 0x200e, 0x200f, 0x2028, 0x2029 => true,
                else => false,
            };
            if (!whitespace) return;
            self.index += length;
        }
    }
};

fn fromExtraRanges(
    allocator: std.mem.Allocator,
    ranges: []const properties.extra.Range,
    value: u8,
) Error!Set {
    var set = Set.init(allocator);
    errdefer set.deinit();
    for (ranges) |range| {
        if (range.value == value) {
            try set.addRange(range.first, range.last);
        }
    }
    try set.finalize();
    return set;
}

fn propertySet(allocator: std.mem.Allocator, name: []const u8) Error!Set {
    if (std.mem.eql(u8, name, "Any")) return full(allocator);
    if (std.mem.eql(u8, name, "ASCII")) return fromRange(allocator, 0, 0x7f);

    if (std.mem.indexOfScalar(u8, name, '=')) |equals| {
        const key = name[0..equals];
        const value = name[equals + 1 ..];
        if (std.mem.eql(u8, key, "gc") or
            std.mem.eql(u8, key, "General_Category"))
        {
            const mask = aliases.generalCategoryMaskFromAlias(value) orelse
                return error.InvalidPattern;
            return fromCategoryMask(allocator, mask);
        }
        if (std.mem.eql(u8, key, "sc") or
            std.mem.eql(u8, key, "Script"))
        {
            const target = aliases.scriptFromAlias(value) orelse
                return error.InvalidPattern;
            return fromScript(allocator, target);
        }
        if (std.mem.eql(u8, key, "scx") or
            std.mem.eql(u8, key, "Script_Extensions"))
        {
            const target = aliases.scriptFromAlias(value) orelse
                return error.InvalidPattern;
            return fromScriptExtensions(allocator, target);
        }
        if (std.mem.eql(u8, key, "age") or std.mem.eql(u8, key, "Age")) {
            const version = ageVersionFromAlias(value) orelse
                return error.InvalidPattern;
            return fromAgeVersion(allocator, version);
        }
        if (std.mem.eql(u8, key, "nt") or
            std.mem.eql(u8, key, "Numeric_Type"))
        {
            const kind: properties.NumericType = if (std.ascii.eqlIgnoreCase(value, "decimal"))
                .decimal
            else if (std.ascii.eqlIgnoreCase(value, "digit"))
                .digit
            else if (std.ascii.eqlIgnoreCase(value, "numeric"))
                .numeric
            else
                return error.InvalidPattern;
            return fromNumericType(allocator, kind);
        }
        if (std.mem.eql(u8, key, "blk") or
            std.mem.eql(u8, key, "Block"))
        {
            if (properties.extra.isNoBlockName(value)) {
                var set = try full(allocator);
                errdefer set.deinit();
                for (properties.extra.blocks) |block| {
                    try set.removeRange(block.first, block.last);
                }
                try set.finalize();
                return set;
            }
            const block = properties.extra.blockFromName(value) orelse
                return error.InvalidPattern;
            return fromRange(allocator, block.first, block.last);
        }
        if (std.mem.eql(u8, key, "lb") or
            std.mem.eql(u8, key, "Line_Break"))
        {
            const class = properties.extra.lineBreakFromName(value) orelse
                return error.InvalidPattern;
            return fromExtraRanges(
                allocator,
                &properties.extra.line_break_ranges,
                @intFromEnum(class),
            );
        }
        if (std.mem.eql(u8, key, "wb") or
            std.mem.eql(u8, key, "Word_Break"))
        {
            const class = properties.extra.wordBreakFromName(value) orelse
                return error.InvalidPattern;
            return fromExtraRanges(
                allocator,
                &properties.extra.word_break_ranges,
                @intFromEnum(class),
            );
        }
        if (std.mem.eql(u8, key, "sb") or
            std.mem.eql(u8, key, "Sentence_Break"))
        {
            const class = properties.extra.sentenceBreakFromName(value) orelse
                return error.InvalidPattern;
            return fromExtraRanges(
                allocator,
                &properties.extra.sentence_break_ranges,
                @intFromEnum(class),
            );
        }
        if (std.mem.eql(u8, key, "GCB") or
            std.mem.eql(u8, key, "gcb") or
            std.mem.eql(u8, key, "Grapheme_Cluster_Break"))
        {
            const class = properties.extra.graphemeBreakFromName(value) orelse
                return error.InvalidPattern;
            return fromExtraRanges(
                allocator,
                &properties.extra.grapheme_break_ranges,
                @intFromEnum(class),
            );
        }
        return error.InvalidPattern;
    }

    if (aliases.binaryPropertyFromAlias(name)) |property| {
        return fromProperty(allocator, property);
    }
    if (aliases.generalCategoryMaskFromAlias(name)) |mask| {
        return fromCategoryMask(allocator, mask);
    }
    if (aliases.scriptFromAlias(name)) |target| {
        return fromScript(allocator, target);
    }
    return error.InvalidPattern;
}

fn ageVersionFromAlias(value: []const u8) ?u16 {
    var text = value;
    if (text.len != 0 and (text[0] == 'V' or text[0] == 'v')) {
        text = text[1..];
    }
    var major: u16 = 0;
    var minor: u16 = 0;
    var seen_separator = false;
    for (text) |byte| {
        if (byte == '.' or byte == '_') {
            seen_separator = true;
            continue;
        }
        if (!std.ascii.isDigit(byte)) return null;
        const digit: u16 = byte - '0';
        if (seen_separator) {
            minor = minor * 10 + digit;
        } else {
            major = major * 10 + digit;
        }
    }
    if (major == 0 or major > 255 or minor > 255) return null;
    return (major << 8) | minor;
}

pub fn fromNumericType(
    allocator: std.mem.Allocator,
    kind: properties.NumericType,
) !Set {
    var set = Set.init(allocator);
    errdefer set.deinit();
    for (0..properties.numeric.rangeCount()) |index| {
        const range = properties.numeric.rangeAt(index);
        if (range.kind != kind) continue;
        try set.addRange(range.first, range.last);
    }
    try set.finalize();
    return set;
}

pub fn fromAgeVersion(
    allocator: std.mem.Allocator,
    version: u16,
) !Set {
    var set = Set.init(allocator);
    errdefer set.deinit();
    for (0..properties.age.rangeCount()) |index| {
        const range = properties.age.rangeAt(index);
        // ICU's Age property is cumulative: Age=6.0 includes everything
        // assigned in Unicode 6.0 or earlier.
        if (range.version > version) continue;
        try set.addRange(range.first, range.last);
    }
    try set.finalize();
    return set;
}
