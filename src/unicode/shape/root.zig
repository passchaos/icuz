//! ICU-compatible Arabic letter shaping (`u_shapeArabic`).
//!
//! The engine converts Arabic letters in the U+06xx range to their positional
//! presentation forms in the U+FBxx/U+FExx ranges, or converts presentation
//! forms back to base letters. It also implements ICU's Lam-Alef handling,
//! tashkeel positioning, digit conversion, and visual-order modes.
//!
//! The state machine and its data tables mirror ICU 78's `ushape.cpp` so the
//! output matches ICU byte for byte. The tables are Unicode-derived positional
//! form data; see `licenses/Unicode-3.0.txt`.

const std = @import("std");
const tables = @import("tables.zig");
const compact = @import("compact.zig");
const scalar = @import("../scalar/root.zig");
const bidi = @import("../bidi/paragraph.zig");
const utf16 = @import("../utf16.zig");

const IRRELEVANT: u16 = 4;
const LAMTYPE: u16 = 16;
const ALEFTYPE: u16 = 32;
const LINKR: u16 = 1;
const LINKL: u16 = 2;
const APRESENT: u16 = 8;
const SHADDA: u16 = 64;
const CSHADDA: u16 = 128;
const COMBINE: u16 = SHADDA + CSHADDA;

const HAMZAFE_CHAR: u21 = 0xfe80;
const HAMZA06_CHAR: u21 = 0x0621;
const YEH_HAMZA_CHAR: u21 = 0x0626;
const LAMALEF_SPACE_SUB = compact.LAMALEF_SPACE_SUB;
const TASHKEEL_SPACE_SUB = compact.TASHKEEL_SPACE_SUB;
const NEW_TAIL_CHAR: u21 = 0xfe73;
const OLD_TAIL_CHAR: u21 = 0x200b;
const LAM_CHAR: u21 = 0x0644;
const SPACE_CHAR: u21 = 0x0020;
const SHADDA_CHAR: u21 = 0xfe7c;
const TATWEEL_CHAR: u21 = 0x0640;
const SHADDA_TATWEEL_CHAR: u21 = 0xfe7d;
const SHADDA06_CHAR: u21 = 0x0651;

/// Positional letter forms. `noop` leaves the text unchanged.
pub const Letters = enum(u8) {
    noop = 0,
    shape = 8,
    unshape = 0x10,
    shape_tashkeel_isolated = 0x18,
};

/// ICU's visual right-to-left mode is an alias of logical mode.
pub const TextDirection = enum(u8) {
    logical = 0,
    visual_ltr = 4,
};

pub const Tashkeel = enum(u32) {
    noop = 0,
    begin = 0x40000,
    end = 0x60000,
    resize = 0x80000,
    replace_by_tatweel = 0xc0000,
};

/// Where generated Lam-Alef and tashkeel spaces go.
pub const LamAlef = enum(u32) {
    resize = 0,
    near = 1,
    end = 2,
    begin = 3,
    auto = 0x10000,
};

pub const Digits = enum(u8) {
    noop = 0,
    en2an = 0x20,
    an2en = 0x40,
    alen2an_init_lr = 0x60,
    alen2an_init_al = 0x80,
};

pub const DigitType = enum(u16) {
    an = 0,
    an_extended = 0x100,
};

/// Options for `shapeArabicAlloc`, mirroring `U_SHAPE_*` bits.
pub const Options = struct {
    letters: Letters = .noop,
    text_direction: TextDirection = .logical,
    tashkeel: Tashkeel = .noop,
    lam_alef: LamAlef = .resize,
    digits: Digits = .noop,
    digit_type: DigitType = .an,
    preserve_presentation: bool = false,
    seen_twocell_near: bool = false,
    yeh_hamza_twocell_near: bool = false,
    spaces_relative_to_text: bool = false,
    tail_new_unicode: bool = false,
    aggregate_tashkeel: bool = false,

    /// Decode ICU `U_SHAPE_*` option bits.
    pub fn fromRaw(raw: u32) Options {
        var result = Options{};
        result.letters = switch (raw & 0x18) {
            8 => .shape,
            0x10 => .unshape,
            0x18 => .shape_tashkeel_isolated,
            else => .noop,
        };
        result.text_direction = if (raw & 4 != 0) .visual_ltr else .logical;
        result.tashkeel = switch (raw & 0xe0000) {
            0x40000 => .begin,
            0x60000 => .end,
            0x80000 => .resize,
            0xc0000 => .replace_by_tatweel,
            else => .noop,
        };
        result.lam_alef = switch (raw & 0x10003) {
            1 => .near,
            2 => .end,
            3 => .begin,
            0x10000 => .auto,
            else => .resize,
        };
        result.digits = switch (raw & 0xe0) {
            0x20 => .en2an,
            0x40 => .an2en,
            0x60 => .alen2an_init_lr,
            0x80 => .alen2an_init_al,
            else => .noop,
        };
        result.digit_type = if (raw & 0x100 != 0) .an_extended else .an;
        result.preserve_presentation = raw & 0x8000 != 0;
        result.seen_twocell_near = raw & 0x200000 != 0;
        result.yeh_hamza_twocell_near = raw & 0x1000000 != 0;
        result.spaces_relative_to_text = raw & 0x4000000 != 0;
        result.tail_new_unicode = raw & 0x8000000 != 0;
        result.aggregate_tashkeel = raw & 0x4000 != 0;
        return result;
    }

    /// Encode the options as ICU `U_SHAPE_*` bits.
    pub fn toRaw(self: Options) u32 {
        var raw: u32 = @intFromEnum(self.letters) |
            @intFromEnum(self.text_direction) |
            @intFromEnum(self.tashkeel) |
            @intFromEnum(self.lam_alef) |
            @intFromEnum(self.digits) |
            @intFromEnum(self.digit_type);
        if (self.preserve_presentation) raw |= 0x8000;
        if (self.seen_twocell_near) raw |= 0x200000;
        if (self.yeh_hamza_twocell_near) raw |= 0x1000000;
        if (self.spaces_relative_to_text) raw |= 0x4000000;
        if (self.tail_new_unicode) raw |= 0x8000000;
        if (self.aggregate_tashkeel) raw |= 0x4000;
        return raw;
    }
};

pub const Error = error{
    InvalidUtf8,
    InvalidUtf16,
    InvalidOption,
    NoSpaceAvailable,
    OutOfMemory,
};

const ShapeVariables = struct {
    tail_char: u21,
    lam_begin: LamAlef,
    lam_end: LamAlef,
    tashkeel_begin: Tashkeel,
    tashkeel_end: Tashkeel,
    spaces_relative: bool,
};

const Aggregated = struct {
    storage: []u21,
    slice: []u21,
};

/// Shape or unshape Arabic text. The result is allocator-owned UTF-8.
pub fn shapeArabicAlloc(
    allocator: std.mem.Allocator,
    text: []const u8,
    options: Options,
) Error![]u8 {
    return shapeAlloc(.utf8, allocator, text, options);
}

/// Shape or unshape Arabic text in UTF-16. The result is allocator-owned.
pub fn shapeArabicUtf16Alloc(
    allocator: std.mem.Allocator,
    units: []const u16,
    options: Options,
) Error![]u16 {
    return shapeAlloc(.utf16, allocator, units, options);
}

/// Append shaped or unshaped Arabic text to `output`. The caller's buffer is
/// reused across calls, so repeated shaping needs no per-call allocation.
pub fn shapeArabicInto(
    allocator: std.mem.Allocator,
    text: []const u8,
    options: Options,
    output: *std.ArrayList(u8),
) Error!void {
    return shapeInto(.utf8, allocator, text, options, output);
}

/// Append shaped or unshaped Arabic text in UTF-16 to `output`.
pub fn shapeArabicUtf16Into(
    allocator: std.mem.Allocator,
    units: []const u16,
    options: Options,
    output: *std.ArrayList(u16),
) Error!void {
    return shapeInto(.utf16, allocator, units, options, output);
}

const Encoding = enum { utf8, utf16 };

fn Input(comptime encoding: Encoding) type {
    return switch (encoding) {
        .utf8 => []const u8,
        .utf16 => []const u16,
    };
}

fn Output(comptime encoding: Encoding) type {
    return switch (encoding) {
        .utf8 => []u8,
        .utf16 => []u16,
    };
}

fn Unit(comptime encoding: Encoding) type {
    return if (encoding == .utf8) u8 else u16;
}

/// Shaping inputs are short and the pipeline allocates decoded scalars, a
/// work buffer, and the encoded result; run it against a stack arena and hand
/// back one exact allocation. Longer inputs retry on the heap.
fn shapeAlloc(
    comptime encoding: Encoding,
    allocator: std.mem.Allocator,
    text: Input(encoding),
    options: Options,
) Error!Output(encoding) {
    var stack: [8192]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&stack);
    // The UTF-16 size is exact before encoding, so its result is allocated
    // once from the caller and needs no copy. The UTF-8 size depends on the
    // final scalar values, so it keeps the arena encode and one exact copy.
    const output_allocator = if (encoding == .utf16)
        allocator
    else
        fixed.allocator();
    if (shapeArabicInner(
        encoding,
        fixed.allocator(),
        output_allocator,
        text,
        options,
    )) |result| {
        if (encoding == .utf16) return result;
        return allocator.dupe(Unit(encoding), result);
    } else |err| switch (err) {
        error.OutOfMemory => {},
        else => return err,
    }
    return shapeArabicInner(encoding, allocator, allocator, text, options);
}

/// Run the pipeline with the working buffers on a stack arena and append the
/// encoded result to the caller's buffer. Long inputs retry on the heap.
fn shapeInto(
    comptime encoding: Encoding,
    allocator: std.mem.Allocator,
    text: Input(encoding),
    options: Options,
    output: *std.ArrayList(Unit(encoding)),
) Error!void {
    const before = output.items.len;
    var stack: [8192]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&stack);
    if (shapeArabicInnerInto(
        encoding,
        fixed.allocator(),
        allocator,
        text,
        options,
        output,
    )) |_| {
        return;
    } else |err| switch (err) {
        error.OutOfMemory => {},
        else => return err,
    }
    output.shrinkRetainingCapacity(before);
    _ = try shapeArabicInnerInto(
        encoding,
        allocator,
        allocator,
        text,
        options,
        output,
    );
}

/// Decode and validate `text` into `source`. Returns whether any presentation
/// form appears, so the buffer-wide conversion pass can be skipped.
fn decodeSource(
    comptime encoding: Encoding,
    allocator: std.mem.Allocator,
    text: Input(encoding),
    source: *std.ArrayList(u21),
    supplementary: *usize,
) Error!bool {
    try source.ensureTotalCapacity(allocator, text.len);
    var has_presentation = false;
    var cursor: usize = 0;
    // The packed decoders validate each sequence and return in registers, so
    // the decode loop avoids the store-forwarding stall of a struct result.
    switch (encoding) {
        .utf8 => {
            while (cursor < text.len) {
                // Arabic letters encode as two-byte sequences with a D8..DB
                // lead. Those leads can never be overlong or a surrogate, so
                // a run of them decodes without the general length ladder or
                // the presentation-form check (U+0600..U+07FF is below it).
                if (text[cursor] >= 0xd8 and text[cursor] <= 0xdb and
                    cursor + 2 <= text.len)
                {
                    while (cursor + 2 <= text.len and
                        text[cursor] >= 0xd8 and text[cursor] <= 0xdb)
                    {
                        const second = text[cursor + 1];
                        if (second & 0xc0 != 0x80) return error.InvalidUtf8;
                        source.appendAssumeCapacity(
                            (@as(u21, text[cursor] & 0x1f) << 6) |
                                (second & 0x3f),
                        );
                        cursor += 2;
                    }
                    continue;
                }
                const decoded = scalar.decodeValidatingPacked(text, cursor);
                if (decoded == scalar.packed_invalid) return error.InvalidUtf8;
                const codepoint = scalar.packedCodepoint(decoded);
                if (codepoint >= 0xfb50 and codepoint <= 0xfefc) {
                    has_presentation = true;
                }
                source.appendAssumeCapacity(codepoint);
                cursor += scalar.packedLength(decoded);
            }
        },
        .utf16 => {
            while (cursor < text.len) {
                const unit = text[cursor];
                // ASCII and the Arabic block are BMP, never surrogates, and
                // hold no presentation forms, so the general decoder and the
                // presentation check can both be skipped.
                if (unit < 0x80) {
                    source.appendAssumeCapacity(unit);
                    cursor += 1;
                    continue;
                }
                if (unit >= 0x0600 and unit <= 0x06ff) {
                    source.appendAssumeCapacity(unit);
                    cursor += 1;
                    continue;
                }
                const decoded = utf16.decodePacked(text, cursor);
                if (decoded == utf16.packed_invalid) return error.InvalidUtf16;
                const codepoint = utf16.packedCodepoint(decoded);
                if (codepoint >= 0xfb50 and codepoint <= 0xfefc) {
                    has_presentation = true;
                }
                if (codepoint > 0xffff) supplementary.* += 1;
                source.appendAssumeCapacity(codepoint);
                cursor += utf16.packedLength(decoded);
            }
        },
    }
    return has_presentation;
}

fn shapeArabicInner(
    comptime encoding: Encoding,
    allocator: std.mem.Allocator,
    output_allocator: std.mem.Allocator,
    text: Input(encoding),
    options: Options,
) Error!Output(encoding) {
    return shapeArabicPipeline(
        encoding,
        false,
        allocator,
        output_allocator,
        text,
        options,
        undefined,
    );
}

fn shapeArabicInnerInto(
    comptime encoding: Encoding,
    allocator: std.mem.Allocator,
    output_allocator: std.mem.Allocator,
    text: Input(encoding),
    options: Options,
    output: *std.ArrayList(Unit(encoding)),
) Error!Output(encoding) {
    return shapeArabicPipeline(
        encoding,
        true,
        allocator,
        output_allocator,
        text,
        options,
        output,
    );
}

fn shapeArabicPipeline(
    comptime encoding: Encoding,
    comptime into: bool,
    allocator: std.mem.Allocator,
    output_allocator: std.mem.Allocator,
    text: Input(encoding),
    options: Options,
    output: if (into) *std.ArrayList(Unit(encoding)) else void,
) Error!Output(encoding) {
    const before = if (into) output.items.len else 0;
    try validateOptions(options);

    var source = std.ArrayList(u21).empty;
    defer source.deinit(allocator);
    // Supplementary scalars are never created or removed by shaping, so the
    // UTF-16 output size is the final scalar count plus this input count.
    var supplementary: usize = 0;
    const has_presentation = try decodeSource(
        encoding,
        allocator,
        text,
        &source,
        &supplementary,
    );
    if (source.items.len == 0) {
        if (into) return output.items[before..];
        return output_allocator.alloc(Unit(encoding), 0);
    }

    // Presentation forms only need converting when the input contains them;
    // the buffer-wide conversion pass is skipped otherwise.
    var shape_options = options;
    if (!has_presentation) shape_options.preserve_presentation = true;

    var shape_vars = ShapeVariables{
        .tail_char = if (options.tail_new_unicode) NEW_TAIL_CHAR else OLD_TAIL_CHAR,
        .lam_begin = .begin,
        .lam_end = .end,
        .tashkeel_begin = .begin,
        .tashkeel_end = .end,
        .spaces_relative = false,
    };

    var aggregated: ?Aggregated = null;
    defer if (aggregated) |value| allocator.free(value.storage);
    var working: []const u21 = source.items;
    if (options.aggregate_tashkeel) {
        aggregated = try aggregateTashkeel(allocator, working, options);
        working = aggregated.?.slice;
    }

    var shaped: ?[]u21 = null;
    defer if (shaped) |storage| allocator.free(storage);
    var result: []const u21 = working;
    var reversed_output = false;

    if (options.letters != .noop) {
        // Only the decomposed forms expand: a resize unshape splits each
        // Lam-Alef presentation form into two scalars. The composed forms
        // write in place or compact markers, so the input length always fits.
        const output_size = if (options.letters == .unshape and
            options.lam_alef == .resize)
            calculateSize(working, options)
        else
            working.len;
        const storage_len = @max(output_size, working.len);
        // The decoded list owns a buffer this large, so shape its scalars in
        // place instead of allocating and copying them.
        const storage: []u21 = if (aggregated == null and
            storage_len <= source.capacity)
            source.items.ptr[0..storage_len]
        else blk: {
            const buffer = try allocator.alloc(u21, storage_len);
            shaped = buffer;
            @memcpy(buffer[0..working.len], working);
            @memset(buffer[working.len..], 0);
            break :blk buffer;
        };

        if (options.text_direction == .logical) {
            invertBufferSpaces(storage[0..working.len]);
        }
        if (options.text_direction == .visual_ltr and
            options.spaces_relative_to_text)
        {
            shape_vars.spaces_relative = true;
            shape_vars.lam_begin = .end;
            shape_vars.lam_end = .begin;
            shape_vars.tashkeel_begin = .end;
            shape_vars.tashkeel_end = .begin;
        }

        var length: usize = undefined;
        switch (options.letters) {
            .shape => {
                if (options.tashkeel != .noop and
                    options.tashkeel != .replace_by_tatweel)
                {
                    length = try shapeUnicode(
                        allocator,
                        storage,
                        working.len,
                        shape_options,
                        2,
                        shape_vars,
                    );
                } else {
                    length = try shapeUnicode(
                        allocator,
                        storage,
                        working.len,
                        shape_options,
                        1,
                        shape_vars,
                    );
                    if (options.tashkeel == .replace_by_tatweel) {
                        length = handleTashkeelWithTatweel(storage[0..length]);
                    }
                }
            },
            .shape_tashkeel_isolated => {
                length = try shapeUnicode(
                    allocator,
                    storage,
                    working.len,
                    shape_options,
                    0,
                    shape_vars,
                );
            },
            .unshape => {
                length = try deShapeUnicode(
                    allocator,
                    storage,
                    working.len,
                    options,
                    shape_vars,
                );
            },
            .noop => unreachable,
        }

        if (options.text_direction == .logical) {
            if (encoding == .utf16 and options.digits == .noop) {
                // The UTF-16 encoder can walk the reversed middle backwards
                // and emit the logical order directly, so the second
                // full-buffer inversion is skipped.
                reversed_output = true;
            } else {
                invertBufferSpaces(storage[0..length]);
            }
        }
        result = storage[0..length];
    }

    try shapeDigits(@constCast(result), options);
    if (into) {
        switch (encoding) {
            .utf8 => try encodeUtf8Append(
                output_allocator,
                result,
                output,
            ),
            .utf16 => if (reversed_output)
                try encodeUtf16AppendReversed(
                    output_allocator,
                    result,
                    result.len + supplementary,
                    output,
                )
            else
                try encodeUtf16Append(
                    output_allocator,
                    result,
                    result.len + supplementary,
                    output,
                ),
        }
        return output.items[before..];
    }
    return switch (encoding) {
        .utf8 => encodeUtf8(output_allocator, result),
        .utf16 => if (reversed_output)
            encodeUtf16Reversed(
                output_allocator,
                result,
                result.len + supplementary,
            )
        else
            encodeUtf16(
                output_allocator,
                result,
                result.len + supplementary,
            ),
    };
}

fn validateOptions(options: Options) Error!void {
    if (options.tashkeel != .noop and
        options.letters == .shape_tashkeel_isolated)
    {
        return error.InvalidOption;
    }
    if (options.tashkeel != .noop and options.letters == .unshape) {
        return error.InvalidOption;
    }
    if (options.aggregate_tashkeel) {
        if (options.lam_alef != .resize) return error.InvalidOption;
        if (options.letters != .shape_tashkeel_isolated) {
            return error.InvalidOption;
        }
    }
}

fn encodeUtf16(
    allocator: std.mem.Allocator,
    codepoints: []const u21,
    size: usize,
) Error![]u16 {
    const output = try allocator.alloc(u16, size);
    errdefer allocator.free(output);
    var written: usize = 0;
    for (codepoints) |codepoint| {
        if (codepoint <= 0xffff) {
            output[written] = @intCast(codepoint);
            written += 1;
            continue;
        }
        const value = codepoint - 0x10000;
        output[written] = @intCast(0xd800 + (value >> 10));
        output[written + 1] = @intCast(0xdc00 + (value & 0x3ff));
        written += 2;
    }
    std.debug.assert(written == size);
    return output;
}

/// Append the exact UTF-16 encoding to `output`.
fn encodeUtf16Append(
    allocator: std.mem.Allocator,
    codepoints: []const u21,
    size: usize,
    output: *std.ArrayList(u16),
) Error!void {
    try output.ensureUnusedCapacity(allocator, size);
    const spare = output.unusedCapacitySlice();
    var written: usize = 0;
    for (codepoints) |codepoint| {
        if (codepoint <= 0xffff) {
            spare[written] = @intCast(codepoint);
            written += 1;
            continue;
        }
        const value = codepoint - 0x10000;
        spare[written] = @intCast(0xd800 + (value >> 10));
        spare[written + 1] = @intCast(0xdc00 + (value & 0x3ff));
        written += 2;
    }
    std.debug.assert(written == size);
    output.items.len += written;
}

/// Leading and trailing space runs preserved by the logical inversion.
const EdgeSpaces = struct { left: usize, right: usize };

inline fn bufferEdgeSpaces(buffer: []const u21) EdgeSpaces {
    var left: usize = 0;
    while (left < buffer.len and buffer[left] == SPACE_CHAR) left += 1;
    var right: usize = 0;
    if (left < buffer.len) {
        while (buffer[buffer.len - 1 - right] == SPACE_CHAR) right += 1;
    }
    return .{ .left = left, .right = right };
}

/// Encode a logically reversed buffer: the preserved edge spaces stay in
/// place and the reversed middle is walked backwards.
fn encodeUtf16Reversed(
    allocator: std.mem.Allocator,
    buffer: []const u21,
    size: usize,
) Error![]u16 {
    const output = try allocator.alloc(u16, size);
    errdefer allocator.free(output);
    var written: usize = 0;
    const edges = bufferEdgeSpaces(buffer);
    var i: usize = 0;
    while (i < edges.left) : (i += 1) {
        output[written] = @intCast(buffer[i]);
        written += 1;
    }
    i = buffer.len - edges.right;
    while (i > edges.left) {
        i -= 1;
        const codepoint = buffer[i];
        if (codepoint <= 0xffff) {
            output[written] = @intCast(codepoint);
            written += 1;
            continue;
        }
        const value = codepoint - 0x10000;
        output[written] = @intCast(0xd800 + (value >> 10));
        output[written + 1] = @intCast(0xdc00 + (value & 0x3ff));
        written += 2;
    }
    i = buffer.len - edges.right;
    while (i < buffer.len) : (i += 1) {
        output[written] = @intCast(buffer[i]);
        written += 1;
    }
    std.debug.assert(written == size);
    return output;
}

/// Append a logically reversed buffer to `output`.
fn encodeUtf16AppendReversed(
    allocator: std.mem.Allocator,
    buffer: []const u21,
    size: usize,
    output: *std.ArrayList(u16),
) Error!void {
    try output.ensureUnusedCapacity(allocator, size);
    const spare = output.unusedCapacitySlice();
    var written: usize = 0;
    const edges = bufferEdgeSpaces(buffer);
    var i: usize = 0;
    while (i < edges.left) : (i += 1) {
        spare[written] = @intCast(buffer[i]);
        written += 1;
    }
    i = buffer.len - edges.right;
    while (i > edges.left) {
        i -= 1;
        const codepoint = buffer[i];
        if (codepoint <= 0xffff) {
            spare[written] = @intCast(codepoint);
            written += 1;
            continue;
        }
        const value = codepoint - 0x10000;
        spare[written] = @intCast(0xd800 + (value >> 10));
        spare[written + 1] = @intCast(0xdc00 + (value & 0x3ff));
        written += 2;
    }
    i = buffer.len - edges.right;
    while (i < buffer.len) : (i += 1) {
        spare[written] = @intCast(buffer[i]);
        written += 1;
    }
    std.debug.assert(written == size);
    output.items.len += written;
}

/// Append the UTF-8 encoding to `output` with one exact reservation.
fn encodeUtf8Append(
    allocator: std.mem.Allocator,
    codepoints: []const u21,
    output: *std.ArrayList(u8),
) Error!void {
    var size: usize = 0;
    for (codepoints) |codepoint| {
        size += if (codepoint < 0x80)
            1
        else if (codepoint < 0x800)
            2
        else if (codepoint < 0x10000)
            3
        else
            4;
    }
    try output.ensureUnusedCapacity(allocator, size);
    const spare = output.unusedCapacitySlice();
    var written: usize = 0;
    for (codepoints) |codepoint| {
        if (codepoint >= 0x800 and codepoint < 0x10000 and
            written + 4 <= size)
        {
            const bytes: u32 = (@as(u32, 0xE0 | (codepoint >> 12))) |
                (@as(u32, 0x80 | ((codepoint >> 6) & 0x3F)) << 8) |
                (@as(u32, 0x80 | (codepoint & 0x3F)) << 16);
            std.mem.writeInt(u32, spare[written..][0..4], bytes, .little);
            written += 3;
        } else {
            written += scalar.encodeUtf8(spare[written..], codepoint);
        }
    }
    output.items.len += written;
}

fn encodeUtf8(
    allocator: std.mem.Allocator,
    codepoints: []const u21,
) Error![]u8 {
    var output = std.ArrayList(u8).empty;
    errdefer output.deinit(allocator);
    try output.ensureTotalCapacity(allocator, codepoints.len * 4);
    const spare = output.unusedCapacitySlice();
    var written: usize = 0;
    for (codepoints) |codepoint| {
        // Shaped Arabic is overwhelmingly three-byte presentation forms, so
        // one 32-bit store replaces the generic encoder's three byte stores.
        if (codepoint >= 0x800 and codepoint < 0x10000) {
            const bytes: u32 = (@as(u32, 0xE0 | (codepoint >> 12))) |
                (@as(u32, 0x80 | ((codepoint >> 6) & 0x3F)) << 8) |
                (@as(u32, 0x80 | (codepoint & 0x3F)) << 16);
            std.mem.writeInt(u32, spare[written..][0..4], bytes, .little);
            written += 3;
        } else {
            written += scalar.encodeUtf8(spare[written..][0..4], codepoint);
        }
    }
    output.items.len = written;
    return output.toOwnedSlice(allocator);
}

fn aggregateTashkeel(
    allocator: std.mem.Allocator,
    source: []const u21,
    options: Options,
) Error!Aggregated {
    const logical = options.text_direction == .logical;
    const step: isize = if (logical) 1 else -1;
    const end: isize = if (logical) @intCast(source.len) else -1;
    var i: isize = if (logical) -1 else @intCast(source.len);
    var j: isize = if (logical) -1 else 2 * @as(isize, @intCast(source.len));
    var aggregation_possible = true;
    var prev: u21 = 0;
    var prev_link: u16 = 0;
    var curr_link: u16 = 0;
    var new_length: usize = 0;

    const storage = try allocator.alloc(u21, 2 * source.len);
    errdefer allocator.free(storage);

    while (true) {
        i += step;
        if (i == end) break;
        prev_link = curr_link;
        curr_link = getLink(source[@intCast(i)]);
        if (((prev_link | curr_link) & COMBINE) == COMBINE and
            aggregation_possible)
        {
            aggregation_possible = false;
            const lower = @min(prev, source[@intCast(i)]);
            const combined = lower - 0x064c + 0xfc5e;
            storage[@intCast(j)] = combined;
            curr_link = getLink(combined);
        } else {
            aggregation_possible = true;
            j += step;
            if (j < 0) return error.InvalidOption;
            storage[@intCast(j)] = source[@intCast(i)];
            prev = source[@intCast(i)];
            new_length += 1;
        }
    }

    if (logical) {
        return .{ .storage = storage, .slice = storage[0..new_length] };
    }
    const start: usize = @intCast(j);
    std.mem.copyForwards(u21, storage[0..new_length], storage[start .. start + new_length]);
    return .{ .storage = storage, .slice = storage[0..new_length] };
}

fn getLink(codepoint: u21) u16 {
    if (codepoint >= 0x0622 and codepoint <= 0x06d3) {
        return tables.ara_link[codepoint - 0x0622];
    }
    if (codepoint == 0x200d) return 3;
    if (codepoint >= 0x206d and codepoint <= 0x206f) return 4;
    if (codepoint >= 0xfb50 and codepoint <= 0xfc62) {
        return tables.pres_a_link[codepoint - 0xfb50];
    }
    if (codepoint >= 0xfe70 and codepoint <= 0xfefc) {
        return tables.pres_b_link[codepoint - 0xfe70];
    }
    return 0;
}

fn changeLamAlef(codepoint: u21) u21 {
    return switch (codepoint) {
        0x0622 => 0x065c,
        0x0623 => 0x065d,
        0x0625 => 0x065e,
        0x0627 => 0x065f,
        else => 0,
    };
}

fn isTashkeelChar(codepoint: u21) bool {
    return codepoint >= 0x064b and codepoint <= 0x0652;
}

fn isTashkeelCharFe(codepoint: u21) bool {
    return codepoint >= 0xfe70 and codepoint <= 0xfe7f;
}

fn isAlefChar(codepoint: u21) bool {
    return codepoint == 0x0622 or codepoint == 0x0623 or
        codepoint == 0x0625 or codepoint == 0x0627;
}

fn isLamAlefChar(codepoint: u21) bool {
    return codepoint >= 0xfef5 and codepoint <= 0xfefc;
}

fn isTailChar(codepoint: u21) bool {
    return codepoint == OLD_TAIL_CHAR or codepoint == NEW_TAIL_CHAR;
}

fn isSeenTailFamilyChar(codepoint: u21) bool {
    if (codepoint >= 0xfeb1 and codepoint < 0xfebf) {
        return tables.tail_family_isolated_final[codepoint - 0xfeb1] != 0;
    }
    return false;
}

fn isSeenFamilyChar(codepoint: u21) bool {
    return codepoint >= 0x0633 and codepoint <= 0x0636;
}

fn isAlefMaksouraChar(codepoint: u21) bool {
    return codepoint == 0xfeef or codepoint == 0xfef0 or codepoint == 0x0649;
}

fn isYehHamzaChar(codepoint: u21) bool {
    return codepoint == 0xfe89 or codepoint == 0xfe8a;
}

fn isTashkeelOnTatweelChar(codepoint: u21) u8 {
    if (codepoint >= 0xfe70 and codepoint <= 0xfe7f and
        codepoint != NEW_TAIL_CHAR and codepoint != 0xfe75 and
        codepoint != SHADDA_TATWEEL_CHAR)
    {
        return tables.tashkeel_medial[codepoint - 0xfe70];
    }
    if ((codepoint >= 0xfcf2 and codepoint <= 0xfcf4) or
        codepoint == SHADDA_TATWEEL_CHAR)
    {
        return 2;
    }
    return 0;
}

fn isIsolatedTashkeelChar(codepoint: u21) u8 {
    if (codepoint >= 0xfe70 and codepoint <= 0xfe7f and
        codepoint != NEW_TAIL_CHAR and codepoint != 0xfe75)
    {
        return 1 - tables.tashkeel_medial[codepoint - 0xfe70];
    }
    if (codepoint >= 0xfc5e and codepoint <= 0xfc63) return 1;
    return 0;
}

fn shapeUnicode(
    allocator: std.mem.Allocator,
    storage: []u21,
    length: usize,
    options: Options,
    tashkeel_flag: u8,
    shape_vars: ShapeVariables,
) Error!usize {
    const dest = storage[0..length];

    if (!options.preserve_presentation) {
        for (dest) |*codepoint| {
            const input = codepoint.*;
            if (input >= 0xfb50 and input <= 0xfbff) {
                const converted = tables.convert_fb[input - 0xfb50];
                if (converted != 0) codepoint.* = converted;
            } else if (input >= 0xfe70 and input <= 0xfefc) {
                codepoint.* = tables.convert_fe[input - 0xfe70];
            }
        }
    }

    var lamalef_found = false;
    var seenfam_found = false;
    var yehhamza_found = false;
    var tashkeel_found = false;
    // The seen-family and yeh-hamza flags only feed the two-cell
    // composition, which is a no-op unless one of those options is set.
    const track_seen_yeh = options.yeh_hamza_twocell_near or
        options.seen_twocell_near;

    var i: isize = @as(isize, @intCast(length)) - 1;
    const iend: isize = -1;
    const step: isize = -1;

    var curr_link = getLink(dest[@intCast(i)]);
    var last_pos: isize = i;
    var nx: isize = -2;
    var nw: isize = 0;
    var prev_link: u16 = 0;
    var last_link: u16 = 0;
    var next_link: u16 = 0;

    while (i != iend) {
        // `curr_link` is always the link of the scalar at `i`: it is seeded
        // from it, refreshed from the same position each step, and the
        // Lam-Alef rewrite updates both together.
        if ((curr_link & 0xff00) > 0 or (curr_link & IRRELEVANT) != 0) {
            nw = i + step;
            while (nx < 0) {
                if (nw == iend) {
                    next_link = 0;
                    nx = 3000;
                } else {
                    next_link = getLink(dest[@intCast(nw)]);
                    if ((next_link & IRRELEVANT) == 0) {
                        nx = nw;
                    } else {
                        nw += step;
                    }
                }
            }

            if ((curr_link & ALEFTYPE) > 0 and (last_link & LAMTYPE) > 0) {
                lamalef_found = true;
                const w_lamalef = changeLamAlef(dest[@intCast(i)]);
                if (w_lamalef != 0) {
                    dest[@intCast(i)] = LAMALEF_SPACE_SUB;
                    dest[@intCast(last_pos)] = w_lamalef;
                    i = last_pos;
                }
                last_link = prev_link;
                curr_link = getLink(w_lamalef);
            }

            if (track_seen_yeh) {
                if (i > 0 and dest[@intCast(i - 1)] == SPACE_CHAR) {
                    if (isSeenFamilyChar(dest[@intCast(i)])) {
                        seenfam_found = true;
                    } else if (dest[@intCast(i)] == YEH_HAMZA_CHAR) {
                        yehhamza_found = true;
                    }
                } else if (i == 0) {
                    if (isSeenFamilyChar(dest[0])) {
                        seenfam_found = true;
                    } else if (dest[0] == YEH_HAMZA_CHAR) {
                        yehhamza_found = true;
                    }
                }
            }

            var shape: u16 = tables.shape_table[
                ((next_link & (LINKR | LINKL)) * 4 +
                    (last_link & (LINKR | LINKL))) * 4 +
                    (curr_link & (LINKR | LINKL))
            ];

            const shaped_char = dest[@intCast(i)];
            if ((curr_link & (LINKR | LINKL)) == 1) {
                shape &= 1;
            } else if (isTashkeelChar(shaped_char)) {
                if ((last_link & LINKL) != 0 and
                    (next_link & LINKR) != 0 and
                    tashkeel_flag == 1 and
                    shaped_char != 0x064c and shaped_char != 0x064d)
                {
                    shape = 1;
                    if ((next_link & ALEFTYPE) == ALEFTYPE and
                        (last_link & LAMTYPE) == LAMTYPE)
                    {
                        shape = 0;
                    }
                } else if (tashkeel_flag == 2 and
                    shaped_char == SHADDA06_CHAR)
                {
                    shape = 1;
                } else {
                    shape = 0;
                }
            }

            if ((shaped_char ^ 0x0600) < 0x100) {
                if (isTashkeelChar(shaped_char)) {
                    if (tashkeel_flag == 2 and shaped_char != SHADDA06_CHAR) {
                        dest[@intCast(i)] = TASHKEEL_SPACE_SUB;
                        tashkeel_found = true;
                    } else {
                        const position = irrelevantPosition(shaped_char);
                        dest[@intCast(i)] = 0xfe70 + position + shape;
                    }
                } else if ((curr_link & APRESENT) > 0) {
                    dest[@intCast(i)] = 0xfb50 + (curr_link >> 8) + shape;
                } else if ((curr_link >> 8) > 0 and
                    (curr_link & IRRELEVANT) == 0)
                {
                    dest[@intCast(i)] = 0xfe70 + (curr_link >> 8) + shape;
                }
            }
        }

        if ((curr_link & IRRELEVANT) == 0) {
            prev_link = last_link;
            last_link = curr_link;
            last_pos = i;
        }

        i += step;
        if (i == nx) {
            curr_link = next_link;
            nx = -2;
        } else if (i != iend) {
            curr_link = getLink(dest[@intCast(i)]);
        }
    }

    var dest_length = length;
    if (lamalef_found or tashkeel_found) {
        dest_length = handleGeneratedSpaces(dest[0..dest_length], options, shape_vars);
    }
    if (seenfam_found or yehhamza_found) {
        dest_length = try expandCompositChar(
            allocator,
            storage,
            dest_length,
            options,
            shape_vars,
            false,
        );
    }
    return dest_length;
}

fn irrelevantPosition(codepoint: u21) u21 {
    const index = codepoint - 0x064b;
    return @as(u21, index) * 2;
}

fn deShapeUnicode(
    allocator: std.mem.Allocator,
    storage: []u21,
    length: usize,
    options: Options,
    shape_vars: ShapeVariables,
) Error!usize {
    const buffer = storage[0..length];
    const yeh_hamza_compose = options.yeh_hamza_twocell_near;
    const seen_compose = options.seen_twocell_near;
    var lamalef_found = false;

    for (buffer, 0..) |*codepoint, index| {
        const input = codepoint.*;
        if (input >= 0xfb50 and input <= 0xfbff) {
            const converted = tables.convert_fb[input - 0xfb50];
            if (converted != 0) codepoint.* = converted;
        } else if (yeh_hamza_compose and
            (input == HAMZA06_CHAR or input == HAMZAFE_CHAR) and
            index + 1 < buffer.len and
            isAlefMaksouraChar(buffer[index + 1]))
        {
            codepoint.* = SPACE_CHAR;
            buffer[index + 1] = YEH_HAMZA_CHAR;
        } else if (seen_compose and isTailChar(input) and
            index + 1 < buffer.len and
            isSeenTailFamilyChar(buffer[index + 1]))
        {
            codepoint.* = SPACE_CHAR;
        } else if (input >= 0xfe70 and input <= 0xfef4) {
            codepoint.* = tables.convert_fe[input - 0xfe70];
        }
        if (isLamAlefChar(codepoint.*)) lamalef_found = true;
    }

    if (lamalef_found) {
        return expandCompositChar(allocator, storage, length, options, shape_vars, true);
    }
    return length;
}

fn calculateSize(source: []const u21, options: Options) usize {
    var size = source.len;
    const lam_alef_resize = options.lam_alef == .resize;
    const tashkeel_resize = options.tashkeel == .resize;
    const shaping = options.letters == .shape or
        options.letters == .shape_tashkeel_isolated;

    if (shaping and lam_alef_resize or
        (options.letters == .shape and tashkeel_resize))
    {
        if (options.text_direction == .visual_ltr) {
            for (source, 0..) |codepoint, index| {
                if ((isAlefChar(codepoint) and index + 1 < source.len and
                    source[index + 1] == LAM_CHAR) or
                    isTashkeelCharFe(codepoint))
                {
                    size -= 1;
                }
            }
        } else {
            for (source, 0..) |codepoint, index| {
                if ((codepoint == LAM_CHAR and index + 1 < source.len and
                    isAlefChar(source[index + 1])) or
                    isTashkeelCharFe(codepoint))
                {
                    size -= 1;
                }
            }
        }
    }

    if (options.letters == .unshape and lam_alef_resize) {
        for (source) |codepoint| {
            if (isLamAlefChar(codepoint)) size += 1;
        }
    }
    return size;
}

fn handleGeneratedSpaces(
    buffer: []u21,
    options: Options,
    shape_vars: ShapeVariables,
) usize {
    var length = buffer.len;

    const lam_resize = options.lam_alef == .resize;
    const tashkeel_resize = options.tashkeel == .resize;
    if (lam_resize or tashkeel_resize) {
        length = compact.markers(buffer, lam_resize, tashkeel_resize);
    }

    if (options.lam_alef == .near) {
        replaceMarkers(buffer[0..length], true, false);
    }

    const lam_begin = options.lam_alef == shape_vars.lam_begin or
        (options.lam_alef == .auto and shape_vars.spaces_relative);
    const tashkeel_begin = options.tashkeel == shape_vars.tashkeel_begin;
    if (lam_begin or tashkeel_begin) {
        moveMarkersToBegin(buffer[0..length], lam_begin, tashkeel_begin);
    }

    const lam_end = options.lam_alef == shape_vars.lam_end or
        (options.lam_alef == .auto and !shape_vars.spaces_relative);
    const tashkeel_end = options.tashkeel == shape_vars.tashkeel_end;
    if (lam_end or tashkeel_end) {
        moveMarkersToEnd(buffer[0..length], lam_end, tashkeel_end);
    }
    return length;
}

fn replaceMarkers(buffer: []u21, lam: bool, tashkeel: bool) void {
    for (buffer) |*codepoint| {
        if ((lam and codepoint.* == LAMALEF_SPACE_SUB) or
            (tashkeel and codepoint.* == TASHKEEL_SPACE_SUB))
        {
            codepoint.* = SPACE_CHAR;
        }
    }
}

fn moveMarkersToBegin(buffer: []u21, lam: bool, tashkeel: bool) void {
    var count: usize = 0;
    var write = buffer.len;
    var read = buffer.len;
    while (read > 0) {
        read -= 1;
        const codepoint = buffer[read];
        if ((lam and codepoint == LAMALEF_SPACE_SUB) or
            (tashkeel and codepoint == TASHKEEL_SPACE_SUB))
        {
            count += 1;
            continue;
        }
        write -= 1;
        buffer[write] = codepoint;
    }
    @memset(buffer[0..count], SPACE_CHAR);
}

fn moveMarkersToEnd(buffer: []u21, lam: bool, tashkeel: bool) void {
    var write: usize = 0;
    var count: usize = 0;
    for (buffer) |codepoint| {
        if ((lam and codepoint == LAMALEF_SPACE_SUB) or
            (tashkeel and codepoint == TASHKEEL_SPACE_SUB))
        {
            count += 1;
            continue;
        }
        buffer[write] = codepoint;
        write += 1;
    }
    @memset(buffer[write .. write + count], SPACE_CHAR);
}

fn expandCompositChar(
    allocator: std.mem.Allocator,
    storage: []u21,
    length: usize,
    options: Options,
    shape_vars: ShapeVariables,
    deshape: bool,
) Error!usize {
    if (deshape) {
        switch (options.lam_alef) {
            .auto => {
                if (!shape_vars.spaces_relative) {
                    expandAtEnd(allocator, storage[0..length]) catch |err| switch (err) {
                        error.NoSpaceAvailable => {
                            expandAtBegin(allocator, storage[0..length]) catch |begin_err| switch (begin_err) {
                                error.NoSpaceAvailable => {
                                    try expandAtNear(
                                        storage[0..length],
                                        false,
                                        false,
                                        true,
                                        shape_vars,
                                    );
                                },
                                else => return begin_err,
                            };
                        },
                        else => return err,
                    };
                } else {
                    expandAtBegin(allocator, storage[0..length]) catch |err| switch (err) {
                        error.NoSpaceAvailable => {
                            expandAtEnd(allocator, storage[0..length]) catch |end_err| switch (end_err) {
                                error.NoSpaceAvailable => {
                                    try expandAtNear(
                                        storage[0..length],
                                        false,
                                        false,
                                        true,
                                        shape_vars,
                                    );
                                },
                                else => return end_err,
                            };
                        },
                        else => return err,
                    };
                }
            },
            .end => try expandAtEnd(allocator, storage[0..length]),
            .begin => try expandAtBegin(allocator, storage[0..length]),
            .near => try expandAtNear(
                storage[0..length],
                false,
                false,
                true,
                shape_vars,
            ),
            .resize => return expandResize(storage, length),
        }
        return length;
    }

    if (options.yeh_hamza_twocell_near or options.seen_twocell_near) {
        try expandAtNear(
            storage[0..length],
            options.seen_twocell_near,
            options.yeh_hamza_twocell_near,
            false,
            shape_vars,
        );
    }
    return length;
}

fn expandResize(storage: []u21, length: usize) Error!usize {
    var count: usize = 0;
    for (storage[0..length]) |codepoint| {
        if (isLamAlefChar(codepoint)) count += 1;
    }
    if (count == 0) return length;
    const new_length = length + count;
    if (new_length > storage.len) return error.OutOfMemory;

    var read = length;
    var write = new_length;
    while (read > 0) {
        read -= 1;
        const codepoint = storage[read];
        if (isLamAlefChar(codepoint)) {
            write -= 1;
            storage[write] = LAM_CHAR;
            write -= 1;
            storage[write] = tables.convert_lam_alef[codepoint - 0xfef5];
        } else {
            write -= 1;
            storage[write] = codepoint;
        }
    }
    return new_length;
}

fn expandAtBegin(allocator: std.mem.Allocator, buffer: []u21) Error!void {
    var count_left: usize = 0;
    while (count_left < buffer.len and buffer[count_left] == SPACE_CHAR) {
        count_left += 1;
    }
    if (count_left == buffer.len) return;

    const temp = try allocator.alloc(u21, buffer.len);
    defer allocator.free(temp);
    @memset(temp, 0);

    var i: isize = @as(isize, @intCast(buffer.len)) - 1;
    var j: isize = i;
    while (i >= 0 and j >= 0) {
        const codepoint = buffer[@intCast(i)];
        if (count_left > 0 and isLamAlefChar(codepoint)) {
            temp[@intCast(j)] = LAM_CHAR;
            temp[@intCast(j - 1)] = tables.convert_lam_alef[codepoint - 0xfef5];
            j -= 1;
            count_left -= 1;
        } else {
            if (count_left == 0 and isLamAlefChar(codepoint)) {
                return error.NoSpaceAvailable;
            }
            temp[@intCast(j)] = codepoint;
        }
        i -= 1;
        j -= 1;
    }
    @memcpy(buffer, temp);
}

fn expandAtEnd(allocator: std.mem.Allocator, buffer: []u21) Error!void {
    var count_right: usize = 0;
    var input_size = buffer.len;
    while (input_size > 0 and buffer[input_size - 1] == SPACE_CHAR) {
        count_right += 1;
        input_size -= 1;
    }

    const temp = try allocator.alloc(u21, buffer.len);
    defer allocator.free(temp);
    @memset(temp, 0);

    var i: isize = @as(isize, @intCast(buffer.len - count_right)) - 1;
    var j: isize = @as(isize, @intCast(buffer.len)) - 1;
    while (i >= 0 and j >= 0) {
        const codepoint = buffer[@intCast(i)];
        if (count_right > 0 and isLamAlefChar(codepoint)) {
            temp[@intCast(j)] = LAM_CHAR;
            temp[@intCast(j - 1)] = tables.convert_lam_alef[codepoint - 0xfef5];
            j -= 1;
            count_right -= 1;
        } else {
            if (count_right == 0 and isLamAlefChar(codepoint)) {
                return error.NoSpaceAvailable;
            }
            temp[@intCast(j)] = codepoint;
        }
        i -= 1;
        j -= 1;
    }

    if (count_right > 0) {
        std.mem.copyForwards(
            u21,
            temp[0 .. buffer.len - count_right],
            temp[count_right..],
        );
        @memset(temp[buffer.len - count_right ..], SPACE_CHAR);
    }
    @memcpy(buffer, temp);
}

fn expandAtNear(
    buffer: []u21,
    seen_tail: bool,
    yeh_hamza: bool,
    lam_alef: bool,
    shape_vars: ShapeVariables,
) Error!void {
    var i: usize = 0;
    while (i < buffer.len) : (i += 1) {
        if (seen_tail and isSeenTailFamilyChar(buffer[i])) {
            if (i > 0 and buffer[i - 1] == SPACE_CHAR) {
                buffer[i - 1] = shape_vars.tail_char;
            } else {
                return error.NoSpaceAvailable;
            }
        } else if (yeh_hamza and isYehHamzaChar(buffer[i])) {
            if (i > 0 and buffer[i - 1] == SPACE_CHAR) {
                const converted = buffer[i];
                buffer[i] = tables.yeh_hamza_to_yeh[converted - 0xfe89];
                buffer[i - 1] = HAMZAFE_CHAR;
            } else {
                return error.NoSpaceAvailable;
            }
        } else if (lam_alef and i + 1 < buffer.len and
            isLamAlefChar(buffer[i + 1]))
        {
            if (buffer[i] == SPACE_CHAR) {
                const lamalef = buffer[i + 1];
                buffer[i + 1] = LAM_CHAR;
                buffer[i] = tables.convert_lam_alef[lamalef - 0xfef5];
            } else {
                return error.NoSpaceAvailable;
            }
        }
    }
}

fn handleTashkeelWithTatweel(buffer: []u21) usize {
    for (buffer) |*codepoint| {
        const on_tatweel = isTashkeelOnTatweelChar(codepoint.*);
        if (on_tatweel == 1) {
            codepoint.* = TATWEEL_CHAR;
        } else if (on_tatweel == 2) {
            codepoint.* = SHADDA_TATWEEL_CHAR;
        } else if (isIsolatedTashkeelChar(codepoint.*) != 0 and
            codepoint.* != SHADDA_CHAR)
        {
            codepoint.* = SPACE_CHAR;
        }
    }
    return buffer.len;
}

fn invertBufferSpaces(buffer: []u21) void {
    if (buffer.len == 0) return;
    var count_left: usize = 0;
    while (count_left < buffer.len and buffer[count_left] == SPACE_CHAR) {
        count_left += 1;
    }
    var count_right: usize = 0;
    if (count_left < buffer.len) {
        while (buffer[buffer.len - 1 - count_right] == SPACE_CHAR) {
            count_right += 1;
        }
    }
    var i = count_left;
    var j = buffer.len - count_right;
    // The buffer holds scalars in four-byte slots, so reversing eight slots
    // at a time with a lane permute avoids the scalar swap chain that
    // dominates the two full-buffer passes of logical shaping.
    const lanes = 8;
    const Vec = @Vector(lanes, u32);
    const reverse_mask = [_]i32{
        lanes - 1, lanes - 2, lanes - 3, lanes - 4,
        lanes - 5, lanes - 6, lanes - 7, lanes - 8,
    };
    const slots: []u32 = std.mem.bytesAsSlice(u32, std.mem.sliceAsBytes(buffer));
    while (i + lanes <= j) {
        j -= lanes;
        const head: Vec = slots[i..][0..lanes].*;
        const tail: Vec = slots[j..][0..lanes].*;
        slots[i..][0..lanes].* = @bitCast(@shuffle(u32, tail, undefined, reverse_mask));
        slots[j..][0..lanes].* = @bitCast(@shuffle(u32, head, undefined, reverse_mask));
        i += lanes;
    }
    while (i < j) {
        j -= 1;
        if (i >= j) break;
        const temp = buffer[i];
        buffer[i] = buffer[j];
        buffer[j] = temp;
        i += 1;
    }
}

fn shapeDigits(buffer: []u21, options: Options) Error!void {
    if (options.digits == .noop) return;
    const digit_base: u21 = switch (options.digit_type) {
        .an => 0x0660,
        .an_extended => 0x06f0,
    };
    switch (options.digits) {
        .en2an => {
            const offset = digit_base - 0x30;
            for (buffer) |*codepoint| {
                if (codepoint.* >= 0x30 and codepoint.* <= 0x39) {
                    codepoint.* += offset;
                }
            }
        },
        .an2en => {
            const offset = digit_base - 0x30;
            for (buffer) |*codepoint| {
                if (codepoint.* >= digit_base and
                    codepoint.* <= digit_base + 9)
                {
                    codepoint.* -= offset;
                }
            }
        },
        .alen2an_init_lr => try shapeDigitsWithContext(
            buffer,
            digit_base,
            options.text_direction == .logical,
            false,
        ),
        .alen2an_init_al => try shapeDigitsWithContext(
            buffer,
            digit_base,
            options.text_direction == .logical,
            true,
        ),
        .noop => unreachable,
    }
}

fn shapeDigitsWithContext(
    buffer: []u21,
    digit_base: u21,
    logical: bool,
    initial_al: bool,
) Error!void {
    var last_strong_was_al = initial_al;
    const offset = digit_base - 0x30;
    if (logical) {
        for (buffer) |*codepoint| {
            switch (bidi.classForCodepoint(codepoint.*)) {
                .l, .r => last_strong_was_al = false,
                .al => last_strong_was_al = true,
                .en => {
                    if (last_strong_was_al and
                        codepoint.* >= 0x30 and codepoint.* <= 0x39)
                    {
                        codepoint.* += offset;
                    }
                },
                else => {},
            }
        }
    } else {
        var index = buffer.len;
        while (index > 0) {
            index -= 1;
            const codepoint = &buffer[index];
            switch (bidi.classForCodepoint(codepoint.*)) {
                .l, .r => last_strong_was_al = false,
                .al => last_strong_was_al = true,
                .en => {
                    if (last_strong_was_al and
                        codepoint.* >= 0x30 and codepoint.* <= 0x39)
                    {
                        codepoint.* += offset;
                    }
                },
                else => {},
            }
        }
    }
}

test "shape and unshape Arabic letters" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const shaped = try shapeArabicAlloc(allocator, "سلام", .{ .letters = .shape });
    defer allocator.free(shaped);
    try testing.expectEqualStrings("ﺳﻼﻡ", shaped);

    const unshaped = try shapeArabicAlloc(allocator, "ﻻ", .{ .letters = .unshape });
    defer allocator.free(unshaped);
    try testing.expectEqualStrings("لا", unshaped);

    const word = try shapeArabicAlloc(
        allocator,
        "العربية",
        .{ .letters = .shape },
    );
    defer allocator.free(word);
    try testing.expectEqualStrings("ﺍﻟﻌﺮﺑﻴﺔ", word);
}

test "shape digits and preserve presentation forms" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const digits = try shapeArabicAlloc(
        allocator,
        "abc 123 سلام 456",
        .{ .digits = .en2an },
    );
    defer allocator.free(digits);
    try testing.expectEqualStrings("abc ١٢٣ سلام ٤٥٦", digits);

    const preserved = try shapeArabicAlloc(
        allocator,
        "ﺑ",
        .{ .letters = .shape, .preserve_presentation = true },
    );
    defer allocator.free(preserved);
    try testing.expectEqualStrings("ﺑ", preserved);
}

const conformance = @embedFile("conformance.bin");

test "ICU Arabic shaping conformance" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    try testing.expect(conformance.len >= 12);
    try testing.expectEqualSlices(u8, "CJSH", conformance[0..4]);
    try testing.expectEqual(@as(u8, 1), conformance[4]);
    const case_count = std.mem.readInt(u32, conformance[8..12], .little);
    var offset: usize = 12;
    var index: usize = 0;
    while (index < case_count) : (index += 1) {
        const raw = std.mem.readInt(u32, conformance[offset..][0..4], .little);
        const input_len = std.mem.readInt(
            u16,
            conformance[offset + 4 ..][0..2],
            .little,
        );
        const expected_len = std.mem.readInt(
            u16,
            conformance[offset + 6 ..][0..2],
            .little,
        );
        offset += 8;
        const input = conformance[offset..][0..input_len];
        offset += input_len;
        const expected = conformance[offset..][0..expected_len];
        offset += expected_len;

        const options = Options.fromRaw(raw);
        const actual = try shapeArabicAlloc(allocator, input, options);
        defer allocator.free(actual);
        testing.expectEqualStrings(expected, actual) catch |err| {
            std.debug.print(
                "shaping case {d} options=0x{x}\n",
                .{ index, raw },
            );
            return err;
        };

        // The UTF-16 entry must produce the same text for the same options.
        const units = try utf16.utf8ToUtf16Alloc(allocator, input);
        defer allocator.free(units);
        const expected_units = try utf16.utf8ToUtf16Alloc(allocator, expected);
        defer allocator.free(expected_units);
        const actual_units = try shapeArabicUtf16Alloc(
            allocator,
            units,
            options,
        );
        defer allocator.free(actual_units);
        testing.expectEqualSlices(u16, expected_units, actual_units) catch |err| {
            std.debug.print(
                "UTF-16 shaping case {d} options=0x{x}\n",
                .{ index, raw },
            );
            return err;
        };

        // The caller-buffer entries append the same text at the current end.
        var into_buffer = std.ArrayList(u8).empty;
        defer into_buffer.deinit(allocator);
        try into_buffer.append(allocator, 'x');
        try shapeArabicInto(allocator, input, options, &into_buffer);
        testing.expectEqualSlices(u8, expected, into_buffer.items[1..]) catch |err| {
            std.debug.print(
                "shaping Into case {d} options=0x{x}\n",
                .{ index, raw },
            );
            return err;
        };
        var into_units = std.ArrayList(u16).empty;
        defer into_units.deinit(allocator);
        try into_units.append(allocator, 0x58);
        try shapeArabicUtf16Into(allocator, units, options, &into_units);
        testing.expectEqualSlices(u16, expected_units, into_units.items[1..]) catch |err| {
            std.debug.print(
                "UTF-16 shaping Into case {d} options=0x{x}\n",
                .{ index, raw },
            );
            return err;
        };
    }
    try testing.expectEqual(conformance.len, offset);
}
