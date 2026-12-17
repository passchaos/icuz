//! CLDR 48 decimal, percent, and currency number formatting.

const std = @import("std");
const data = @import("numbers_data.zig");
const currencies = @import("currencies.zig");
const plural = @import("plurals.zig");
const misc = @import("misc.zig");
const numbering_systems = @import("numbering_systems.zig");
const units = @import("units.zig");
const plural_ranges = @import("plural_ranges.zig");
const properties = @import("../properties.zig");

/// Append a short byte slice with inline stores. `ArrayList.appendSlice`
/// routes every runtime length through memcpy, and the one- to four-byte
/// pieces of a formatted number (sign, digits, separators) cost more in the
/// call than in the copy.
inline fn appendShort(
    allocator: std.mem.Allocator,
    list: *std.ArrayList(u8),
    bytes: []const u8,
) Error!void {
    if (list.unusedCapacitySlice().len < bytes.len) {
        try list.ensureUnusedCapacity(allocator, bytes.len);
    }
    const dest = list.unusedCapacitySlice();
    const length = bytes.len;
    if (length <= 4) {
        if (length != 0) {
            dest[0] = bytes[0];
            if (length > 1) {
                dest[1] = bytes[1];
                if (length > 2) {
                    dest[2] = bytes[2];
                    if (length > 3) dest[3] = bytes[3];
                }
            }
        }
    } else {
        @memcpy(dest[0..length], bytes);
    }
    list.items.len += length;
}

pub const cldr_version = "48";

pub const Style = enum { decimal, percent, currency, scientific, compact };

pub const CompactStyle = enum { short, long };

pub const CurrencyDisplay = enum { symbol, narrow_symbol, code, name, hidden };

pub const SignMode = enum {
    auto,
    always,
    except_zero,
    accounting,
    accounting_always,
    never,
    negative,
};

pub const GroupingMode = enum { auto, off, min2, on_aligned, thousands, locale };

/// ICU number-skeleton rounding modes. `unnecessary` is rejected by the
/// skeleton parser because formatting has no per-call error channel for it.
pub const RoundingMode = enum {
    half_even,
    half_up,
    half_down,
    up,
    down,
    ceiling,
    floor,
    unnecessary,
    half_ceil,
    half_floor,
    half_trunc,
};

pub const UnitStyle = enum { long, short, narrow };

pub const Options = struct {
    style: Style = .decimal,
    currency: ?[]const u8 = null,
    currency_display: CurrencyDisplay = .symbol,
    accounting: bool = false,
    /// Use the currency's CLDR cash digits and cash rounding increment.
    cash: bool = false,
    min_fraction_digits: ?u8 = null,
    max_fraction_digits: ?u8 = null,
    use_grouping: bool = true,
    grouping: GroupingMode = .auto,
    rounding_mode: RoundingMode = .half_even,
    sign: SignMode = .auto,
    integer_min_digits: u8 = 0,
    scale: u32 = 1,
    /// When false, percent/permille styles do not multiply the value by 100.
    /// ICU number skeletons apply the percent unit without scaling.
    percent_scale: bool = true,
    /// Render the percent pattern with the per-mille sign.
    permille: bool = false,
    /// True when the options came from an ICU number skeleton. Skeletons use
    /// ICU's default precision rather than the locale pattern precision.
    skeleton: bool = false,
    /// Maximum integer digits; 0 means unlimited. ICU skeletons without a
    /// `+` in `integer-width` truncate leading digits.
    integer_max_digits: u8 = 0,
    /// Engineering notation: exponents are multiples of three.
    engineering: bool = false,
    /// Minimum exponent digits in scientific notation (1 when unset).
    exponent_min_digits: u8 = 1,
    /// Always show a sign on the exponent.
    exponent_sign: bool = false,
    /// Round to significant digits instead of fraction digits.
    min_significant_digits: u8 = 0,
    max_significant_digits: u8 = 0,
    /// Base style when `style` is .compact or .scientific: selects the
    /// currency/percent affixes wrapped around the compact/scientific body.
    base_style: Style = .decimal,
    /// Drop a zero fraction part when the rounded value is an integer
    /// (Intl trailingZeroDisplay: "stripIfInteger").
    strip_if_integer: bool = false,
    /// CLDR unit identifier for measure-unit skeletons.
    unit_id: ?[]const u8 = null,
    /// Long or short unit pattern (skeletons default to short).
    unit_style: UnitStyle = .short,
    compact_style: CompactStyle = .short,
    numbering_system: ?[]const u8 = null,
    /// ICU `precision-increment/` rounding: round to a multiple of
    /// `rounding_increment_mantissa * 10^rounding_increment_magnitude`.
    /// A zero mantissa means the increment precision is not active.
    rounding_increment_mantissa: u64 = 0,
    rounding_increment_magnitude: i32 = 0,
};

pub const Error = error{
    InvalidPattern,
    MissingCurrency,
    OutOfMemory,
};

const range_blob = @embedFile("range_data.bin");
const range_header_len = 20;
const range_locale_count = std.mem.readInt(u16, range_blob[8..10], .little);
const range_string_len = std.mem.readInt(u32, range_blob[12..16], .little);
const range_records_offset = range_header_len;
const range_strings_offset = range_records_offset +
    @as(usize, range_locale_count) * 16;

comptime {
    if (range_blob.len < range_header_len or
        !std.mem.eql(u8, range_blob[0..4], "CJRG") or range_blob[4] != 1)
    {
        @compileError("invalid number range data");
    }
    if (range_strings_offset + @as(usize, range_string_len) != range_blob.len) {
        @compileError("invalid number range data lengths");
    }
}

const RangeData = struct {
    infix: []const u8,
    approximately: []const u8,
};

fn rangeStrAt(offset: u32) []const u8 {
    if (offset == 0) return "";
    return std.mem.sliceTo(range_blob[range_strings_offset + offset ..], 0);
}

fn rangeLocaleAt(index: usize) []const u8 {
    const base = range_records_offset + index * 16;
    const id_offset = std.mem.readInt(u32, range_blob[base..][0..4], .little);
    const id_length = range_blob[base + 4];
    return range_blob[range_strings_offset + id_offset ..][0..id_length];
}

fn findRangeLocale(locale_name: []const u8) ?usize {
    var low: usize = 0;
    var high: usize = range_locale_count;
    while (low < high) {
        const middle = low + (high - low) / 2;
        switch (std.mem.order(u8, rangeLocaleAt(middle), locale_name)) {
            .lt => low = middle + 1,
            .gt => high = middle,
            .eq => return middle,
        }
    }
    return null;
}

fn rangeDataFor(locale_name: []const u8) RangeData {
    var index = findRangeLocale(locale_name);
    if (index == null) {
        if (std.mem.indexOfAny(u8, locale_name, "-_")) |position| {
            index = findRangeLocale(locale_name[0..position]);
        }
    }
    const record = index orelse findRangeLocale("en") orelse
        return .{ .infix = "\u{2013}", .approximately = "~" };
    const base = range_records_offset + record * 16;
    return .{
        .infix = rangeStrAt(std.mem.readInt(
            u32,
            range_blob[base + 8 ..][0..4],
            .little,
        )),
        .approximately = rangeStrAt(std.mem.readInt(
            u32,
            range_blob[base + 12 ..][0..4],
            .little,
        )),
    };
}

pub const RangeIdentity = enum {
    single_value,
    approximately_or_single_value,
    approximately,
    range,
};

pub const RangeCollapse = enum { auto, none, unit, all };

pub const RangeOptions = struct {
    number: Options = .{},
    identity: RangeIdentity = .approximately_or_single_value,
    collapse: RangeCollapse = .auto,
};

const RangeAffix = struct {
    prefix: []const u8,
    suffix: []const u8,
    auto_collapse: bool,
    owned: bool = false,
};

fn codepointCount(text: []const u8) usize {
    var count: usize = 0;
    var index: usize = 0;
    while (index < text.len) {
        const length = std.unicode.utf8ByteSequenceLength(text[index]) catch
            return count;
        index += length;
        count += 1;
    }
    return count;
}

fn buildAffixTextAlloc(
    allocator: std.mem.Allocator,
    part: []const u8,
    locale: *const data.Locale,
    currency_display: []const u8,
    percent_symbol: []const u8,
    prefix: bool,
) Error![]u8 {
    var output = std.ArrayList(u8).empty;
    errdefer output.deinit(allocator);
    try appendAffix(
        allocator,
        &output,
        part,
        locale,
        currency_display,
        percent_symbol,
        null,
        prefix,

        true,

        true,
    );
    return output.toOwnedSlice(allocator);
}

fn rangeAffix(
    allocator: std.mem.Allocator,
    locale: *const data.Locale,
    options: *const Options,
    first: []const u8,
    second: []const u8,
) Error!?RangeAffix {
    if (options.style == .currency) {
        const code = options.currency orelse return null;
        if (options.currency_display == .name or
            options.currency_display == .hidden)
        {
            return null;
        }
        const display = currencyDisplayText(
            locale,
            code,
            options.currency_display,
        );
        if (display.len == 0) return null;
        const pattern_text = currencyPatternText(locale, options, display);
        const pattern = parsePatternCached(pattern_text) orelse return null;
        const prefix = try buildAffixTextAlloc(
            allocator,
            pattern.positive_prefix,
            locale,
            display,
            locale.percent,
            true,
        );
        const suffix = try buildAffixTextAlloc(
            allocator,
            pattern.positive_suffix,
            locale,
            display,
            locale.percent,
            false,
        );
        if (!rangeAffixMatches(prefix, suffix, first, second)) {
            allocator.free(prefix);
            allocator.free(suffix);
            return null;
        }
        return .{
            .prefix = prefix,
            .suffix = suffix,
            .auto_collapse = codepointCount(prefix) + codepointCount(suffix) > 1,
            .owned = true,
        };
    }
    if (options.style == .percent) {
        const symbol = if (options.permille) "\u{2030}" else locale.percent;
        const pattern = parsePatternCached(locale.percent_pattern) orelse return null;
        const prefix = try buildAffixTextAlloc(
            allocator,
            pattern.positive_prefix,
            locale,
            "",
            symbol,
            true,
        );
        const suffix = try buildAffixTextAlloc(
            allocator,
            pattern.positive_suffix,
            locale,
            "",
            symbol,
            false,
        );
        if (!rangeAffixMatches(prefix, suffix, first, second)) {
            allocator.free(prefix);
            allocator.free(suffix);
            return null;
        }
        return .{
            .prefix = prefix,
            .suffix = suffix,
            .auto_collapse = codepointCount(prefix) + codepointCount(suffix) > 1,
            .owned = true,
        };
    }
    if (options.style == .compact) {
        // Compact notation appends a unit suffix; share it when both
        // endpoints end with the same non-numeric suffix.
        var length: usize = 0;
        while (length < first.len and length < second.len and
            first[first.len - 1 - length] == second[second.len - 1 - length])
        {
            length += 1;
        }
        if (length == 0) return null;
        const suffix = first[first.len - length ..];
        var has_letter = false;
        for (suffix) |byte| {
            if (byte >= 0x80 or std.ascii.isAlphabetic(byte) or byte == '%') {
                has_letter = true;
            }
        }
        if (!has_letter) return null;
        return .{
            .prefix = "",
            .suffix = suffix,
            .auto_collapse = codepointCount(suffix) > 1,
        };
    }
    return null;
}

fn rangeAffixMatches(
    prefix: []const u8,
    suffix: []const u8,
    first: []const u8,
    second: []const u8,
) bool {
    if (prefix.len > 0 and
        (!std.mem.startsWith(u8, first, prefix) or
            !std.mem.startsWith(u8, second, prefix)))
    {
        return false;
    }
    if (suffix.len > 0 and
        (!std.mem.endsWith(u8, first, suffix) or
            !std.mem.endsWith(u8, second, suffix)))
    {
        return false;
    }
    return true;
}

fn hasCompactSuffix(text: []const u8) bool {
    if (text.len == 0) return false;
    var index = text.len;
    while (index > 0) {
        index -= 1;
        if (text[index] & 0xc0 != 0x80) {
            const codepoint = std.unicode.utf8Decode(text[index..]) catch
                return false;
            return std.ascii.isAlphabetic(@intCast(codepoint & 0xff)) or
                codepoint >= 0x80;
        }
    }
    return false;
}

fn appendSpacedInfix(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    infix: []const u8,
) Error!void {
    if (infix.len > 0 and !std.ascii.isWhitespace(infix[0])) {
        try output.append(allocator, ' ');
    }
    try appendShort(allocator, output, infix);
    if (infix.len > 0 and !std.ascii.isWhitespace(infix[infix.len - 1])) {
        try output.append(allocator, ' ');
    }
}

/// Format a numeric range with ICU's range infix, identity fallback, and
/// affix-collapse heuristics.
pub fn formatRangeAlloc(
    allocator: std.mem.Allocator,
    first: f64,
    second: f64,
    locale_name: []const u8,
    options: RangeOptions,
) Error![]u8 {
    const range = rangeDataFor(locale_name);
    const number_options = options.number;

    // A unit range uses one unit pattern selected by the CLDR plural range
    // category (for example "1-2 days" rather than "1 day - 2 days").
    if (number_options.unit_id) |unit_id| {
        const unit = units.unitFromId(unit_id) orelse return error.InvalidPattern;
        if (unit != .percent and unit != .permille) {
            var inner = options;
            inner.number.unit_id = null;
            const numeric = try formatRangeAlloc(
                allocator,
                first,
                second,
                locale_name,
                inner,
            );
            defer allocator.free(numeric);
            const category = if (first == second)
                rangePluralCategory(locale_name, first, number_options)
            else
                plural_ranges.select(
                    locale_name,
                    rangePluralCategory(locale_name, first, number_options),
                    rangePluralCategory(locale_name, second, number_options),
                );
            return units.applyNumberCategoryAlloc(
                allocator,
                category,
                numeric,
                unit,
                locale_name,
                switch (number_options.unit_style) {
                    .long => .long,
                    .short => .short,
                    .narrow => .narrow,
                },
            );
        }
    }

    if (first == second) {
        switch (options.identity) {
            .single_value, .approximately_or_single_value => {
                return formatAlloc(
                    allocator,
                    first,
                    locale_name,
                    number_options,
                );
            },
            .approximately => {
                const formatted = try formatAlloc(
                    allocator,
                    first,
                    locale_name,
                    number_options,
                );
                defer allocator.free(formatted);
                return std.mem.concat(allocator, u8, &.{
                    range.approximately,
                    formatted,
                });
            },
            .range => {},
        }
    }

    // Currency-name ranges share one name selected by the plural range
    // category, like unit ranges.
    if (number_options.style == .currency and
        number_options.currency_display == .name and
        first >= 0 and second >= 0)
    {
        const code = number_options.currency orelse return error.InvalidPattern;
        var storage: data.Locale = undefined;
        const locale = resolveLocale(locale_name, &number_options, &storage);
        const fraction_digits = number_options.max_fraction_digits orelse
            currencyDigits(code);
        const min_fraction = number_options.min_fraction_digits orelse
            fraction_digits;
        var inner = options;
        inner.number.style = .decimal;
        inner.number.currency = null;
        inner.number.min_fraction_digits = min_fraction;
        inner.number.max_fraction_digits = fraction_digits;
        const numeric = try formatRangeAlloc(
            allocator,
            first,
            second,
            locale_name,
            inner,
        );
        defer allocator.free(numeric);
        const start_category = compactCategory(
            locale_name,
            first,
            fraction_digits,
            fraction_digits,
            0,
            number_options.rounding_mode,
        );
        const category = if (first == second)
            start_category
        else
            plural_ranges.select(
                locale_name,
                start_category,
                compactCategory(
                    locale_name,
                    second,
                    fraction_digits,
                    fraction_digits,
                    0,
                    number_options.rounding_mode,
                ),
            );
        var name: []const u8 = code;
        if (currencyEntry(locale, code)) |entry| {
            name = entry.names[@intFromEnum(category)];
            if (name.len == 0) {
                name = entry.names[@intFromEnum(plural.Category.other)];
            }
            if (name.len == 0) name = code;
        }
        var unit_pattern = locale.currency_unit_patterns[
            @intFromEnum(category)
        ];
        if (unit_pattern.len == 0) {
            unit_pattern = locale.currency_unit_patterns[
                @intFromEnum(plural.Category.other)
            ];
        }
        if (unit_pattern.len == 0) unit_pattern = "{0} {1}";
        return replaceTwoPlaceholdersAlloc(
            allocator,
            unit_pattern,
            numeric,
            name,
        );
    }

    const first_text = try formatAlloc(
        allocator,
        first,
        locale_name,
        number_options,
    );
    defer allocator.free(first_text);
    const second_text = try formatAlloc(
        allocator,
        second,
        locale_name,
        number_options,
    );
    defer allocator.free(second_text);

    if (std.mem.eql(u8, first_text, second_text) and
        options.identity != .range)
    {
        if (options.identity == .single_value) {
            return allocator.dupe(u8, first_text);
        }
        return std.mem.concat(allocator, u8, &.{
            range.approximately,
            first_text,
        });
    }

    var locale_storage: data.Locale = undefined;
    const locale = resolveLocale(locale_name, &number_options, &locale_storage);
    const affix = try rangeAffix(
        allocator,
        locale,
        &number_options,
        first_text,
        second_text,
    );
    defer if (affix) |candidate| {
        if (candidate.owned) {
            allocator.free(candidate.prefix);
            allocator.free(candidate.suffix);
        }
    };

    const sign_differs = (first < 0) != (second < 0);
    var left = first_text;
    var right = second_text;
    var outer_prefix: []const u8 = "";
    var outer_suffix: []const u8 = "";
    var collapsed = false;
    if (affix) |candidate| {
        var should_collapse = switch (options.collapse) {
            .none => false,
            .auto => candidate.auto_collapse,
            .unit, .all => true,
        };
        // Mixed signs make the sign modifiers differ, so ICU does not
        // collapse the shared affixes.
        if (sign_differs) should_collapse = false;
        if (should_collapse) {
            collapsed = true;
            outer_prefix = candidate.prefix;
            outer_suffix = candidate.suffix;
            if (candidate.prefix.len > 0) {
                left = left[candidate.prefix.len..];
                right = right[candidate.prefix.len..];
            }
            if (candidate.suffix.len > 0) {
                left = left[0 .. left.len - candidate.suffix.len];
                right = right[0 .. right.len - candidate.suffix.len];
            }
        }
    }

    const repeat_modifier = !collapsed and
        ((affix != null and
            (affix.?.prefix.len > 0 or affix.?.suffix.len > 0)) or
            first < 0 or second < 0) or
        (!collapsed and options.number.style == .compact and
            (hasCompactSuffix(first_text) or hasCompactSuffix(second_text)));

    var output = std.ArrayList(u8).empty;
    errdefer output.deinit(allocator);
    if (collapsed) try appendShort(allocator, &output, outer_prefix);
    try appendShort(allocator, &output, left);
    if (repeat_modifier) {
        try appendSpacedInfix(allocator, &output, range.infix);
    } else {
        try appendShort(allocator, &output, range.infix);
    }
    try appendShort(allocator, &output, right);
    if (collapsed) try appendShort(allocator, &output, outer_suffix);
    return output.toOwnedSlice(allocator);
}

fn rangePluralCategory(
    locale_name: []const u8,
    value: f64,
    options: Options,
) plural.Category {
    // Match the compact rounding used for unit plural selection.
    const plural_value = if (options.style == .compact and @abs(value) >= 10)
        roundSigned(value, 0, options.rounding_mode)
    else
        value;
    return misc.pluralCategory(locale_name, plural_value);
}

/// Format a floating-point value for one locale.
/// Field categories reported by `formatFieldsAlloc`.
pub const NumberField = enum {
    sign,
    integer,
    grouping_separator,
    decimal_separator,
    fraction,
    currency,
    percent,
    nan,
    infinity,
    compact,
    exponent_separator,
    exponent_integer,
    exponent_sign,
};

/// Byte range of one formatted number field.
pub const NumberFieldPosition = struct {
    field: NumberField,
    start: usize,
    end: usize,
};

fn recordField(
    allocator: std.mem.Allocator,
    fields: ?*std.ArrayList(NumberFieldPosition),
    field: NumberField,
    start: usize,
    end: usize,
) error{OutOfMemory}!void {
    const list = fields orelse return;
    if (end <= start) return;
    try list.append(allocator, .{ .field = field, .start = start, .end = end });
}

pub fn formatAlloc(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: Options,
) Error![]u8 {
    const scaled = value * @as(f64, @floatFromInt(options.scale));
    return switch (options.style) {
        .scientific => formatScientificAlloc(allocator, scaled, locale_name, &options, null),
        .compact => formatCompactAlloc(allocator, scaled, locale_name, &options, null),
        .decimal, .percent, .currency => formatStandardAlloc(
            allocator,
            scaled,
            locale_name,
            &options,
            null,
            null,
        ),
    };
}

/// Append a default decimal format of `value` to `output`. Callers that
/// embed the number in a larger pattern avoid the intermediate allocation
/// that `formatAlloc` returns.
pub fn formatDecimalInto(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    output: *std.ArrayList(u8),
) Error!void {
    return formatStandardInto(
        allocator,
        value,
        null,
        locale_name,
        &Options{},
        null,
        null,
        output,
    );
}

/// Format a decimal, percent, or currency value and report the byte range of
/// every numeric field. Scientific and compact styles format normally but
/// leave `fields` empty.
pub fn formatFieldsAlloc(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: Options,
    fields: *std.ArrayList(NumberFieldPosition),
) Error![]u8 {
    fields.clearRetainingCapacity();
    const scaled = value * @as(f64, @floatFromInt(options.scale));
    return switch (options.style) {
        .decimal, .percent, .currency => formatStandardAlloc(
            allocator,
            scaled,
            locale_name,
            &options,
            fields,
            null,
        ),
        .scientific => formatScientificAlloc(
            allocator,
            scaled,
            locale_name,
            &options,
            fields,
        ),
        .compact => formatCompactAlloc(
            allocator,
            scaled,
            locale_name,
            &options,
            fields,
        ),
    };
}

fn resolveLocale(
    locale_name: []const u8,
    options: *const Options,
    storage: *data.Locale,
) *const data.Locale {
    const split = misc.splitNumberingSystem(locale_name);
    const base = findLocale(split.locale) orelse findLocale("en").?;
    const name = options.numbering_system orelse split.system orelse return base;
    const system = numbering_systems.find(name) orelse return base;
    if (std.mem.eql(u8, name, base.numbering_system)) return base;
    const latn = numbering_systems.find("latn") orelse return base;
    var request_decimal: []const u8 = "";
    var request_group: []const u8 = "";
    var request_minus: []const u8 = "";
    var request_plus: []const u8 = "";
    if (numbering_systems.findOverride(split.locale, name)) |entry| {
        request_decimal = entry.decimal;
        request_group = entry.group;
        request_minus = entry.minus;
        request_plus = entry.plus;
    }
    var default_decimal: []const u8 = "";
    var default_group: []const u8 = "";
    var default_minus: []const u8 = "";
    var default_plus: []const u8 = "";
    if (numbering_systems.findOverride(split.locale, base.numbering_system)) |entry| {
        default_decimal = entry.decimal;
        default_group = entry.group;
        default_minus = entry.minus;
        default_plus = entry.plus;
    }
    storage.* = base.*;
    storage.digits = system.digits;
    storage.decimal = pickSymbol(
        &.{ request_decimal, system.decimal, default_decimal, latn.decimal },
        ".",
    );
    storage.group = pickSymbol(
        &.{ request_group, system.group, default_group, latn.group },
        ",",
    );
    storage.minus = pickSymbol(
        &.{ request_minus, system.minus, default_minus, base.minus },
        "-",
    );
    storage.plus = pickSymbol(
        &.{ request_plus, system.plus, default_plus, base.plus },
        "+",
    );
    return storage;
}

fn pickSymbol(values: []const []const u8, fallback: []const u8) []const u8 {
    for (values) |value| {
        if (value.len != 0) return value;
    }
    return fallback;
}

fn isNegativeForSign(value: f64, mode: SignMode) bool {
    return switch (mode) {
        .never => false,
        .negative, .except_zero => value < 0,
        else => std.math.signbit(value),
    };
}

fn showPlusForSign(value: f64, negative: bool, mode: SignMode) bool {
    if (negative) return false;
    return switch (mode) {
        .always, .accounting_always => true,
        .except_zero => value != 0,
        else => false,
    };
}

fn formatStandardInto(
    allocator: std.mem.Allocator,
    value: f64,
    resolved_locale: ?*const data.Locale,
    locale_name: []const u8,
    options: *const Options,
    fields: ?*std.ArrayList(NumberFieldPosition),
    pattern_override: ?[]const u8,
    output: *std.ArrayList(u8),
) Error!void {
    var locale_storage: data.Locale = undefined;
    const locale = resolved_locale orelse
        resolveLocale(locale_name, options, &locale_storage);
    var currency_display_text: []const u8 = "";
    if (options.style == .currency) {
        const code = options.currency orelse return error.MissingCurrency;
        if (options.currency_display == .name) {
            try formatCurrencyNameInto(
                allocator,
                value,
                locale_name,
                options,
                locale,
                code,
                fields,
                output,
            );
            return;
        }
        currency_display_text = currencyDisplayText(
            locale,
            code,
            options.currency_display,
        );
    }
    const pattern_text = pattern_override orelse switch (options.style) {
        .decimal => locale.decimal_pattern,
        .percent => locale.percent_pattern,
        .currency => currencyPatternText(locale, options, currency_display_text),
        .scientific, .compact => unreachable,
    };
    var pattern = (if (pattern_override == null)
        parsePatternCached(pattern_text)
    else
        parsePattern(pattern_text)) orelse return error.InvalidPattern;
    if (options.style == .percent and !options.percent_scale) {
        pattern.multiplier = 1;
    }

    const percent_symbol = if (options.permille)
        "\u{2030}"
    else
        locale.percent;
    if (std.math.isNan(value)) {
        try appendAffix(
            allocator,
            output,
            pattern.positive_prefix,
            locale,
            currency_display_text,
            percent_symbol,
            fields,
            true,

            pattern.auto_currency_spacing,

            false,
        );
        const nan_start = output.items.len;
        try appendShort(allocator, output, locale.nan);
        try recordField(allocator, fields, .nan, nan_start, output.items.len);
        try appendAffix(
            allocator,
            output,
            pattern.positive_suffix,
            locale,
            currency_display_text,
            percent_symbol,
            fields,
            false,

            pattern.auto_currency_spacing,

            true,
        );
        return;
    }
    if (std.math.isInf(value)) {
        const negative = isNegativeForSign(value, options.sign);
        const show_plus = showPlusForSign(value, negative, options.sign);
        const use_negative_pattern = negative and pattern.has_negative;
        if (use_negative_pattern) {
            try appendAffix(
                allocator,
                output,
                pattern.negative_prefix,
                locale,
                currency_display_text,
                percent_symbol,
                fields,
                true,

                pattern.auto_currency_spacing,

                false,
            );
        } else {
            if (negative) {
                const start = output.items.len;
                try appendShort(allocator, output, locale.minus);
                try recordField(
                    allocator,
                    fields,
                    .sign,
                    start,
                    output.items.len,
                );
            } else if (show_plus) {
                const start = output.items.len;
                try appendShort(allocator, output, locale.plus);
                try recordField(
                    allocator,
                    fields,
                    .sign,
                    start,
                    output.items.len,
                );
            }
            try appendAffix(
                allocator,
                output,
                pattern.positive_prefix,
                locale,
                currency_display_text,
                percent_symbol,
                fields,
                true,

                pattern.auto_currency_spacing,

                false,
            );
        }
        const inf_start = output.items.len;
        try appendShort(allocator, output, locale.infinity);
        try recordField(allocator, fields, .infinity, inf_start, output.items.len);
        try appendAffix(
            allocator,
            output,
            if (use_negative_pattern)
                pattern.negative_suffix
            else
                pattern.positive_suffix,
            locale,
            currency_display_text,
            percent_symbol,
            fields,
            false,

            pattern.auto_currency_spacing,

            true,
        );
        return;
    }

    var min_fraction = options.min_fraction_digits orelse
        pattern.fraction_min;
    var max_fraction = options.max_fraction_digits orelse
        pattern.fraction_max;
    if (options.skeleton) {
        // ICU number skeletons default to at most six fraction digits.
        if (options.min_fraction_digits == null) min_fraction = 0;
        if (options.max_fraction_digits == null) max_fraction = 6;
    }
    var rounding_mantissa = options.rounding_increment_mantissa;
    var rounding_magnitude = options.rounding_increment_magnitude;
    if (options.style == .currency and pattern_override == null) {
        const code = options.currency orelse return error.MissingCurrency;
        const digits = if (options.cash)
            currencyCashDigits(code)
        else
            currencyDigits(code);
        if (options.min_fraction_digits == null) min_fraction = digits;
        if (options.max_fraction_digits == null) max_fraction = digits;
        if (options.cash and rounding_mantissa == 0) {
            const cash_round = currencyCashRounding(code);
            if (cash_round != 0) {
                rounding_mantissa = cash_round;
                rounding_magnitude = -@as(i32, digits);
            }
        }
    }
    if (min_fraction > max_fraction) max_fraction = min_fraction;
    if (max_fraction > 9) max_fraction = 9;
    if (min_fraction > max_fraction) min_fraction = max_fraction;

    const negative = isNegativeForSign(value, options.sign);
    const show_plus = showPlusForSign(value, negative, options.sign);
    const magnitude = @abs(value) *
        @as(f64, @floatFromInt(pattern.multiplier));

    if (options.rounding_mode == .unnecessary) {
        if (rounding_mantissa != 0) {
            const increment = @as(f64, @floatFromInt(
                rounding_mantissa,
            )) * pow10Signed(rounding_magnitude);
            const steps = magnitude / increment;
            if (steps != @floor(steps)) return error.InvalidPattern;
        } else if (options.max_significant_digits > 0) {
            const probe = significantDigits(
                magnitude,
                options.min_significant_digits,
                options.max_significant_digits,
                .half_even,
                negative,
            );
            if (probe.magnitude != magnitude) return error.InvalidPattern;
        } else if (roundingNeeded(magnitude, max_fraction)) {
            return error.InvalidPattern;
        }
    }

    var rounded_magnitude = roundMagnitude(
        magnitude,
        max_fraction,
        options.rounding_mode,
        negative,
    );
    if (rounding_mantissa != 0) {
        const increment = @as(f64, @floatFromInt(
            rounding_mantissa,
        )) * pow10Signed(rounding_magnitude);
        const steps = roundMagnitude(
            magnitude / increment,
            0,
            options.rounding_mode,
            negative,
        );
        rounded_magnitude = steps * increment;
        const fraction: u8 = if (rounding_magnitude >= 0)
            0
        else
            @intCast(@min(
                -rounding_magnitude,
                9,
            ));
        min_fraction = fraction;
        max_fraction = fraction;
    } else if (options.max_significant_digits > 0) {
        const significant = significantDigits(
            magnitude,
            options.min_significant_digits,
            options.max_significant_digits,
            options.rounding_mode,
            negative,
        );
        min_fraction = significant.min_fraction;
        max_fraction = significant.max_fraction;
        rounded_magnitude = significant.magnitude;
    }

    if (options.strip_if_integer and options.max_significant_digits == 0 and
        rounded_magnitude == @floor(rounded_magnitude))
    {
        min_fraction = 0;
        max_fraction = 0;
    }

    var number_buffer: [64]u8 = undefined;
    const formatted = formatFloat(
        &number_buffer,
        rounded_magnitude,
        max_fraction,
    );

    var integer_part = formatted;
    var fraction_part: []const u8 = "";
    if (std.mem.indexOfScalar(u8, formatted, '.')) |dot| {
        integer_part = formatted[0..dot];
        fraction_part = formatted[dot + 1 ..];
    }

    try formatPartsInto(
        allocator,
        integer_part,
        fraction_part,
        min_fraction,
        negative,
        show_plus,
        pattern,
        locale,
        currency_display_text,
        options.use_grouping,
        options.grouping,
        options.integer_min_digits,
        options.integer_max_digits,
        if (options.permille) "\u{2030}" else locale.percent,
        fields,
        output,
    );
}

fn formatStandardAlloc(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: *const Options,
    fields: ?*std.ArrayList(NumberFieldPosition),
    pattern_override: ?[]const u8,
) Error![]u8 {
    // Currency names are built as a complete string; routing them through
    // the append path would copy the result twice.
    if (options.style == .currency and options.currency_display == .name and
        pattern_override == null)
    {
        var locale_storage: data.Locale = undefined;
        const locale = resolveLocale(locale_name, options, &locale_storage);
        const code = options.currency orelse return error.MissingCurrency;
        return formatCurrencyNameAlloc(
            allocator,
            value,
            locale_name,
            options,
            locale,
            code,
            fields,
        );
    }
    // Short results fit in a stack buffer, so the caller-owned slice costs
    // one exact allocation instead of a growable list plus a copy.
    var stack: [256]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&stack);
    var output = std.ArrayList(u8).empty;
    // Typical formatted numbers are well under this bound; reserving once
    // keeps every affix and digit append from remapping the fixed buffer.
    output.ensureTotalCapacity(fixed.allocator(), 64) catch {};
    formatStandardInto(
        fixed.allocator(),
        value,
        null,
        locale_name,
        options,
        fields,
        pattern_override,
        &output,
    ) catch |err| switch (err) {
        error.OutOfMemory => {
            var owned = std.ArrayList(u8).empty;
            errdefer owned.deinit(allocator);
            try formatStandardInto(
                allocator,
                value,
                null,
                locale_name,
                options,
                fields,
                pattern_override,
                &owned,
            );
            return owned.toOwnedSlice(allocator);
        },
        else => return err,
    };
    return allocator.dupe(u8, output.items);
}

/// Localized symbols needed to build DecimalFormat affixes.
pub const Symbols = struct {
    decimal: []const u8,
    group: []const u8,
    percent: []const u8,
    minus: []const u8,
    plus: []const u8,
    nan: []const u8,
    infinity: []const u8,
};

pub fn symbolsFor(locale_name: []const u8, options: Options) Symbols {
    var storage: data.Locale = undefined;
    const locale = resolveLocale(locale_name, &options, &storage);
    return .{
        .decimal = locale.decimal,
        .group = locale.group,
        .percent = locale.percent,
        .minus = locale.minus,
        .plus = locale.plus,
        .nan = locale.nan,
        .infinity = locale.infinity,
    };
}

pub fn currencySymbolFor(
    locale_name: []const u8,
    code: []const u8,
) []const u8 {
    var storage: data.Locale = undefined;
    const options = Options{};
    const locale = resolveLocale(locale_name, &options, &storage);
    return currencyDisplayText(locale, code, .symbol);
}

/// Formats a value with an explicit ICU DecimalFormat pattern.
pub fn formatPatternAlloc(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    pattern_text: []const u8,
    options: Options,
) Error![]u8 {
    return formatStandardAlloc(
        allocator,
        value,
        locale_name,
        &options,
        null,
        pattern_text,
    );
}

/// Returns whether `pattern` is a supported ICU DecimalFormat pattern.
pub fn validatePattern(pattern: []const u8) bool {
    var in_quote = false;
    var index: usize = 0;
    while (index < pattern.len) : (index += 1) {
        const byte = pattern[index];
        if (byte == '\'') {
            if (index + 1 < pattern.len and pattern[index + 1] == '\'') {
                index += 1;
                continue;
            }
            in_quote = !in_quote;
            continue;
        }
        if (in_quote) continue;
        if (byte == 'E' or byte == 'e' or byte == '@') return false;
    }
    return parsePattern(pattern) != null;
}

/// Returns the pattern's minimum integer digit count.
pub fn patternIntegerMinDigits(pattern: []const u8) ?u8 {
    const parsed = parsePattern(pattern) orelse return null;
    return parsed.integer_min;
}

/// Format an integer value for one locale.
pub fn formatIntegerAlloc(
    allocator: std.mem.Allocator,
    value: i64,
    locale_name: []const u8,
    options: Options,
) Error![]u8 {
    if (options.style == .scientific or options.style == .compact or
        options.scale != 1 or options.max_significant_digits > 0 or
        (options.style == .currency and
            (options.currency_display == .name or
                options.currency_display == .hidden)))
    {
        return formatAlloc(allocator, @floatFromInt(value), locale_name, options);
    }
    var locale_storage: data.Locale = undefined;
    const locale = resolveLocale(locale_name, &options, &locale_storage);
    var currency_display_text: []const u8 = "";
    if (options.style == .currency) {
        const code = options.currency orelse return error.MissingCurrency;
        currency_display_text = currencyDisplayText(
            locale,
            code,
            options.currency_display,
        );
    }
    const pattern_text = switch (options.style) {
        .decimal => locale.decimal_pattern,
        .percent => locale.percent_pattern,
        .currency => currencyPatternText(locale, &options, currency_display_text),
        .scientific, .compact => unreachable,
    };
    const pattern = parsePatternCached(pattern_text) orelse
        return error.InvalidPattern;

    var min_fraction = options.min_fraction_digits orelse
        pattern.fraction_min;
    var max_fraction = options.max_fraction_digits orelse
        pattern.fraction_max;
    if (options.skeleton) {
        // ICU number skeletons default to at most six fraction digits.
        if (options.min_fraction_digits == null) min_fraction = 0;
        if (options.max_fraction_digits == null) max_fraction = 6;
    }
    if (options.style == .currency) {
        const code = options.currency orelse return error.MissingCurrency;
        const digits = currencyDigits(code);
        if (options.min_fraction_digits == null) min_fraction = digits;
        if (options.max_fraction_digits == null) max_fraction = digits;
    }
    if (min_fraction > max_fraction) min_fraction = max_fraction;

    var magnitude: u128 = @abs(value);
    magnitude *= pattern.multiplier;

    var digits_buffer: [48]u8 = undefined;
    const integer_digits = std.fmt.bufPrint(
        &digits_buffer,
        "{d}",
        .{magnitude},
    ) catch return error.OutOfMemory;

    var fraction_buffer: [8]u8 = undefined;
    const fraction_len = @min(@as(usize, min_fraction), fraction_buffer.len);
    @memset(fraction_buffer[0..fraction_len], '0');

    var output = std.ArrayList(u8).empty;
    errdefer output.deinit(allocator);
    const negative = isNegativeForSign(@floatFromInt(value), options.sign);
    try formatPartsInto(
        allocator,
        integer_digits,
        fraction_buffer[0..fraction_len],
        min_fraction,
        negative,
        showPlusForSign(@floatFromInt(value), negative, options.sign),
        pattern,
        locale,
        currency_display_text,
        options.use_grouping,
        options.grouping,
        options.integer_min_digits,
        options.integer_max_digits,
        if (options.permille) "\u{2030}" else locale.percent,
        null,
        &output,
    );
    return output.toOwnedSlice(allocator);
}

/// Format a value using a compact ICU-style number skeleton.
pub fn formatSkeletonAlloc(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    skeleton: []const u8,
) Error![]u8 {
    const options = try parseSkeletonCached(skeleton);
    if (options.unit_id) |unit_id| {
        const unit = units.unitFromId(unit_id) orelse
            return error.InvalidPattern;
        var inner = options;
        inner.unit_id = null;
        const number_text = try formatAlloc(
            allocator,
            value,
            locale_name,
            inner,
        );
        defer allocator.free(number_text);
        // ICU rounds compact operands before selecting the unit's plural
        // form; this matters for locales such as Arabic.
        const plural_value = if (inner.style == .compact and @abs(value) >= 10)
            roundSigned(value, 0, options.rounding_mode)
        else
            value;
        return units.applyNumberAlloc(
            allocator,
            plural_value,
            number_text,
            unit,
            locale_name,
            switch (options.unit_style) {
                .long => .long,
                .short => .short,
                .narrow => .narrow,
            },
        );
    }
    return formatAlloc(allocator, value, locale_name, options);
}

/// Format a number skeleton and report field positions. Unit skeletons shift
/// the number's field offsets into the final unit pattern; scientific and
/// compact skeletons leave `fields` empty.
pub fn formatSkeletonFieldsAlloc(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    skeleton: []const u8,
    fields: *std.ArrayList(NumberFieldPosition),
) Error![]u8 {
    fields.clearRetainingCapacity();
    const options = try parseSkeletonCached(skeleton);
    if (options.unit_id) |unit_id| {
        const unit = units.unitFromId(unit_id) orelse
            return error.InvalidPattern;
        var inner = options;
        inner.unit_id = null;
        const number_text = try formatFieldsAlloc(
            allocator,
            value,
            locale_name,
            inner,
            fields,
        );
        defer allocator.free(number_text);
        const plural_value = if (inner.style == .compact and @abs(value) >= 10)
            roundSigned(value, 0, options.rounding_mode)
        else
            value;
        const result = try units.applyNumberAlloc(
            allocator,
            plural_value,
            number_text,
            unit,
            locale_name,
            switch (options.unit_style) {
                .long => .long,
                .short => .short,
                .narrow => .narrow,
            },
        );
        if (std.mem.indexOf(u8, result, number_text)) |offset| {
            if (offset != 0) {
                for (fields.items) |*position| {
                    position.start += offset;
                    position.end += offset;
                }
            }
        } else {
            fields.clearRetainingCapacity();
        }
        return result;
    }
    return formatFieldsAlloc(allocator, value, locale_name, options, fields);
}

/// Format an integer using a compact ICU-style number skeleton.
pub fn formatSkeletonIntegerAlloc(
    allocator: std.mem.Allocator,
    value: i64,
    locale_name: []const u8,
    skeleton: []const u8,
) Error![]u8 {
    const options = try parseSkeletonCached(skeleton);
    return formatIntegerAlloc(allocator, value, locale_name, options);
}

fn parseSkeleton(skeleton: []const u8) Error!Options {
    var options = Options{ .skeleton = true };
    var unit_width_set = false;
    var tokens = std.mem.tokenizeAny(u8, skeleton, " \t\r\n");
    while (tokens.next()) |token| {
        if (std.mem.eql(u8, token, "percent")) {
            // ICU's percent unit does not scale the value in skeletons.
            options.style = .percent;
            options.percent_scale = false;
        } else if (std.mem.eql(u8, token, "permille")) {
            options.style = .percent;
            options.percent_scale = false;
            options.permille = true;
        } else if (std.mem.eql(u8, token, "decimal") or
            std.mem.eql(u8, token, "notation-simple"))
        {
            options.style = .decimal;
        } else if (std.mem.eql(u8, token, "scientific") or
            std.mem.eql(u8, token, "notation-scientific"))
        {
            options.style = .scientific;
        } else if (std.mem.eql(u8, token, "engineering")) {
            options.style = .scientific;
            options.engineering = true;
        } else if (std.mem.startsWith(u8, token, "scientific/") or
            std.mem.startsWith(u8, token, "engineering/"))
        {
            options.style = .scientific;
            if (std.mem.startsWith(u8, token, "engineering/")) {
                options.engineering = true;
            }
            const suffix = if (std.mem.startsWith(u8, token, "engineering/"))
                token["engineering/".len..]
            else
                token["scientific/".len..];
            var digits: u8 = 0;
            for (suffix) |byte| {
                // '+' only allows more exponent digits than the minimum.
                if (byte == '+') {
                    continue;
                } else if (byte == 'e') {
                    digits += 1;
                } else {
                    return error.InvalidPattern;
                }
            }
            options.exponent_min_digits = @max(digits, 1);
        } else if (token[0] == '@') {
            var minimum: u8 = 0;
            var maximum: u8 = 0;
            for (token) |byte| {
                if (byte == '@') {
                    minimum += 1;
                    maximum += 1;
                } else if (byte == '#') {
                    maximum += 1;
                } else {
                    return error.InvalidPattern;
                }
            }
            if (minimum == 0) return error.InvalidPattern;
            options.min_significant_digits = minimum;
            options.max_significant_digits = maximum;
            options.rounding_increment_mantissa = 0;
        } else if (std.mem.eql(u8, token, "integer")) {
            options.style = .decimal;
            options.min_fraction_digits = 0;
            options.max_fraction_digits = 0;
        } else if (std.mem.eql(u8, token, "compact-short") or
            std.mem.eql(u8, token, "notation-compact-short"))
        {
            options.style = .compact;
            options.compact_style = .short;
        } else if (std.mem.eql(u8, token, "compact-long") or
            std.mem.eql(u8, token, "notation-compact-long"))
        {
            options.style = .compact;
            options.compact_style = .long;
        } else if (std.mem.eql(u8, token, "group-off")) {
            options.use_grouping = false;
            options.grouping = .off;
        } else if (std.mem.eql(u8, token, "group-on") or
            std.mem.eql(u8, token, "group-auto") or
            std.mem.eql(u8, token, "group-on-aligned"))
        {
            options.use_grouping = true;
            options.grouping = .on_aligned;
        } else if (std.mem.eql(u8, token, "group-min2")) {
            options.grouping = .min2;
        } else if (std.mem.eql(u8, token, "group-thousands")) {
            options.grouping = .thousands;
        } else if (std.mem.eql(u8, token, "precision-integer")) {
            options.min_fraction_digits = 0;
            options.max_fraction_digits = 0;
        } else if (std.mem.eql(u8, token, "precision-unlimited")) {
            options.min_fraction_digits = 0;
            options.max_fraction_digits = 9;
        } else if (std.mem.eql(u8, token, "precision-currency-standard")) {
            options.min_fraction_digits = null;
            options.max_fraction_digits = null;
        } else if (std.mem.startsWith(u8, token, "currency/")) {
            const code = token["currency/".len..];
            if (code.len == 0) return error.InvalidPattern;
            // Currency is a unit; keep an explicit notation style.
            if (options.style == .decimal) options.style = .currency;
            options.currency = code;
        } else if (std.mem.startsWith(u8, token, "measure-unit/")) {
            const unit_id = token["measure-unit/".len..];
            if (unit_id.len == 0) return error.InvalidPattern;
            options.unit_id = unit_id;
            if (!unit_width_set) options.unit_style = .short;
        } else if (std.mem.startsWith(u8, token, "unit-width-")) {
            const width = token["unit-width-".len..];
            if (std.mem.eql(u8, width, "iso-code")) {
                options.currency_display = .code;
            } else if (std.mem.eql(u8, width, "full-name")) {
                options.currency_display = .name;
                options.unit_style = .long;
                unit_width_set = true;
            } else if (std.mem.eql(u8, width, "hidden")) {
                options.currency_display = .hidden;
            } else if (std.mem.eql(u8, width, "short")) {
                options.currency_display = .symbol;
                options.unit_style = .short;
                unit_width_set = true;
            } else if (std.mem.eql(u8, width, "narrow")) {
                options.currency_display = .symbol;
                options.unit_style = .narrow;
                unit_width_set = true;
            } else {
                return error.InvalidPattern;
            }
        } else if (std.mem.startsWith(u8, token, "sign-")) {
            const mode = token["sign-".len..];
            if (std.mem.eql(u8, mode, "always")) {
                options.sign = .always;
            } else if (std.mem.eql(u8, mode, "except-zero")) {
                options.sign = .except_zero;
            } else if (std.mem.eql(u8, mode, "accounting")) {
                options.sign = .accounting;
                options.accounting = true;
            } else if (std.mem.eql(u8, mode, "accounting-always")) {
                options.sign = .accounting_always;
                options.accounting = true;
            } else if (std.mem.eql(u8, mode, "auto") or
                std.mem.eql(u8, mode, "negative"))
            {
                options.sign = .auto;
            } else {
                return error.InvalidPattern;
            }
        } else if (std.mem.startsWith(u8, token, "integer-width/")) {
            var digits: u8 = 0;
            var unlimited = false;
            for (token["integer-width/".len..]) |byte| {
                if (byte == '0') {
                    digits += 1;
                } else if (byte == '+') {
                    unlimited = true;
                } else if (byte != '*') {
                    return error.InvalidPattern;
                }
            }
            options.integer_min_digits = digits;
            options.integer_max_digits = if (unlimited) 0 else digits;
        } else if (std.mem.startsWith(u8, token, "scale/")) {
            options.scale = std.fmt.parseInt(
                u32,
                token["scale/".len..],
                10,
            ) catch return error.InvalidPattern;
        } else if (std.mem.startsWith(u8, token, "precision-increment/")) {
            const increment = parseIncrement(
                token["precision-increment/".len..],
            ) orelse return error.InvalidPattern;
            options.rounding_increment_mantissa = increment.mantissa;
            options.rounding_increment_magnitude = increment.magnitude;
            options.min_fraction_digits = null;
            options.max_fraction_digits = null;
            options.min_significant_digits = 0;
            options.max_significant_digits = 0;
        } else if (token.len >= 2 and token[0] == '.') {
            var minimum: u8 = 0;
            var maximum: u8 = 0;
            for (token[1..]) |byte| {
                if (byte == '0') {
                    minimum += 1;
                    maximum += 1;
                } else if (byte == '#') {
                    maximum += 1;
                } else {
                    return error.InvalidPattern;
                }
            }
            if (maximum == 0) return error.InvalidPattern;
            options.min_fraction_digits = minimum;
            options.max_fraction_digits = maximum;
            options.rounding_increment_mantissa = 0;
        } else if (std.mem.startsWith(u8, token, "rounding-mode-")) {
            const mode = token["rounding-mode-".len..];
            if (std.mem.eql(u8, mode, "half-even")) {
                options.rounding_mode = .half_even;
            } else if (std.mem.eql(u8, mode, "half-up")) {
                options.rounding_mode = .half_up;
            } else if (std.mem.eql(u8, mode, "half-down")) {
                options.rounding_mode = .half_down;
            } else if (std.mem.eql(u8, mode, "up")) {
                options.rounding_mode = .up;
            } else if (std.mem.eql(u8, mode, "down")) {
                options.rounding_mode = .down;
            } else if (std.mem.eql(u8, mode, "ceiling")) {
                options.rounding_mode = .ceiling;
            } else if (std.mem.eql(u8, mode, "floor")) {
                options.rounding_mode = .floor;
            } else if (std.mem.eql(u8, mode, "unnecessary")) {
                options.rounding_mode = .unnecessary;
            } else {
                return error.InvalidPattern;
            }
        } else {
            return error.InvalidPattern;
        }
    }
    return options;
}

const Increment = struct {
    mantissa: u64,
    magnitude: i32,
};

/// Parse an ICU `precision-increment` value: a positive decimal such as
/// `0.05`, `.5`, `5`, or `1.5`.
fn parseIncrement(text: []const u8) ?Increment {
    if (text.len == 0) return null;
    var mantissa: u64 = 0;
    var digits: usize = 0;
    var fraction_digits: i32 = 0;
    var seen_dot = false;
    for (text) |byte| {
        if (byte == '.') {
            if (seen_dot) return null;
            seen_dot = true;
            continue;
        }
        if (byte < '0' or byte > '9') return null;
        const digit: u64 = byte - '0';
        if (mantissa > (std.math.maxInt(u64) - digit) / 10) return null;
        mantissa = mantissa * 10 + digit;
        digits += 1;
        if (seen_dot) fraction_digits += 1;
    }
    if (digits == 0 or mantissa == 0) return null;
    return .{ .mantissa = mantissa, .magnitude = -fraction_digits };
}

const compact_magnitudes = [_]u64{
    1000,
    10000,
    100000,
    1000000,
    10000000,
    100000000,
    1000000000,
    10000000000,
    100000000000,
    1000000000000,
    10000000000000,
    100000000000000,
};

const CompactFormat = struct {
    int_digits: u8,
    fraction_digits: u8,
    start: usize,
    end: usize,
};

fn parseCompactFormat(pattern: []const u8) ?CompactFormat {
    var start: ?usize = null;
    var end: usize = 0;
    var index: usize = 0;
    while (index < pattern.len) : (index += 1) {
        const character = pattern[index];
        if (character == '0' or character == '#' or
            character == '.' or character == ',')
        {
            if (start == null) start = index;
            end = index + 1;
        } else if (start != null) {
            break;
        }
    }
    const numeric_start = start orelse return null;
    var int_digits: u8 = 0;
    var fraction_digits: u8 = 0;
    var seen_dot = false;
    for (pattern[numeric_start..end]) |character| {
        if (character == '.') {
            seen_dot = true;
        } else if (character == '0') {
            if (seen_dot) {
                fraction_digits += 1;
            } else {
                int_digits += 1;
            }
        }
    }
    if (int_digits == 0) int_digits = 1;
    return .{
        .int_digits = int_digits,
        .fraction_digits = fraction_digits,
        .start = numeric_start,
        .end = end,
    };
}

fn compactUsable(entry: data.Compact) bool {
    if (entry.exact_one.len != 0) return true;
    for (entry.patterns) |pattern| {
        if (pattern.len != 0) return true;
    }
    return false;
}

fn compactCategory(
    locale_name: []const u8,
    value: f64,
    fraction_digits: u8,
    min_fraction: u8,
    exponent: u8,
    rounding_mode: RoundingMode,
) plural.Category {
    const magnitude = @abs(value);
    const scale = pow10(fraction_digits);
    const rounded = roundMagnitude(
        magnitude,
        fraction_digits,
        rounding_mode,
        value < 0,
    );
    if (fraction_digits == 0) {
        return plural.category(locale_name, .{
            .n = rounded,
            .i = @intFromFloat(rounded),
            .v = 0,
            .w = 0,
            .f = 0,
            .t = 0,
            .e = exponent,
        });
    }
    const integer_part: u64 = @intFromFloat(@floor(rounded));
    const fraction_value: u64 = @intFromFloat(
        @round((rounded - @floor(rounded)) * scale),
    );
    var trimmed = fraction_value;
    var trimmed_digits: u32 = fraction_digits;
    while (trimmed_digits > 0 and trimmed % 10 == 0) {
        trimmed /= 10;
        trimmed_digits -= 1;
    }
    const visible_digits = @max(trimmed_digits, min_fraction);
    return plural.category(locale_name, .{
        .n = rounded,
        .i = integer_part,
        // Trailing zeros are visible down to the minimum fraction digits.
        .v = @intCast(visible_digits),
        .w = @intCast(trimmed_digits),
        .f = fraction_value,
        .t = trimmed,
        .e = exponent,
    });
}

fn formatScientificAlloc(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: *const Options,
    fields: ?*std.ArrayList(NumberFieldPosition),
) Error![]u8 {
    // Scientific results are short; build them on the stack and allocate the
    // returned slice exactly once.
    var stack: [256]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&stack);
    var output = std.ArrayList(u8).empty;
    output.ensureTotalCapacity(fixed.allocator(), 64) catch {};
    formatScientificInto(
        fixed.allocator(),
        value,
        locale_name,
        options,
        fields,
        &output,
    ) catch |err| switch (err) {
        error.OutOfMemory => {
            var owned = std.ArrayList(u8).empty;
            errdefer owned.deinit(allocator);
            try formatScientificInto(
                allocator,
                value,
                locale_name,
                options,
                fields,
                &owned,
            );
            return owned.toOwnedSlice(allocator);
        },
        else => return err,
    };
    return allocator.dupe(u8, output.items);
}

fn formatScientificBodyInto(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    locale: *const data.Locale,
    options: *const Options,
    fields: ?*std.ArrayList(NumberFieldPosition),
    output: *std.ArrayList(u8),
) Error!void {
    const magnitude = @abs(value);
    var exponent: i32 = 0;
    if (magnitude != 0) {
        exponent = floorLog10(magnitude);
        const scaled = magnitude / pow10Signed(exponent);
        if (scaled >= 10.0) exponent += 1;
        if (scaled < 1.0) exponent -= 1;
    }
    if (options.engineering and magnitude != 0) {
        exponent = @divFloor(exponent, 3) * 3;
    }
    const power = pow10Signed(exponent);
    if (power == 0) return error.InvalidPattern;
    var mantissa = if (magnitude == 0) 0.0 else magnitude / power;
    const max_fraction = options.max_fraction_digits orelse 6;
    if (roundMagnitude(
        mantissa,
        max_fraction,
        options.rounding_mode,
        false,
    ) >= 10.0) {
        exponent += 1;
        mantissa /= 10.0;
        if (options.engineering) {
            const aligned = @divFloor(exponent, 3) * 3;
            if (aligned != exponent) {
                exponent = aligned;
                mantissa = if (magnitude == 0)
                    0.0
                else
                    magnitude / pow10Signed(exponent);
            }
        }
    }

    var mantissa_fields: std.ArrayList(NumberFieldPosition) = .empty;
    defer mantissa_fields.deinit(allocator);
    try formatStandardInto(
        allocator,
        mantissa,
        locale,
        locale_name,
        &.{
            .style = .decimal,
            .min_fraction_digits = options.min_fraction_digits orelse 0,
            .max_fraction_digits = max_fraction,
            .use_grouping = false,
            .rounding_mode = options.rounding_mode,
            .min_significant_digits = options.min_significant_digits,
            .max_significant_digits = options.max_significant_digits,
            .sign = .auto,
        },
        if (fields != null) &mantissa_fields else null,
        null,
        output,
    );
    if (fields) |list| try list.appendSlice(allocator, mantissa_fields.items);

    const sep_start = output.items.len;
    try appendShort(allocator, output, locale.exponential);
    try recordField(
        allocator,
        fields,
        .exponent_separator,
        sep_start,
        output.items.len,
    );
    if (exponent < 0) {
        const sign_start = output.items.len;
        try appendShort(allocator, output, locale.minus);
        try recordField(
            allocator,
            fields,
            .exponent_sign,
            sign_start,
            output.items.len,
        );
        exponent = -exponent;
    } else if (options.exponent_sign) {
        const sign_start = output.items.len;
        try appendShort(allocator, output, locale.plus);
        try recordField(
            allocator,
            fields,
            .exponent_sign,
            sign_start,
            output.items.len,
        );
    }
    const digits_start = output.items.len;
    var buffer: [12]u8 = undefined;
    const digit_length = formatUnsigned(&buffer, @intCast(exponent));
    const digits = buffer[0..digit_length];
    var padding = if (digits.len < options.exponent_min_digits)
        options.exponent_min_digits - @as(u8, @intCast(digits.len))
    else
        0;
    if (hasAsciiDigits(locale)) {
        while (padding > 0) : (padding -= 1) {
            try output.append(allocator, '0');
        }
        try appendShort(allocator, output, digits);
    } else {
        while (padding > 0) : (padding -= 1) {
            try appendCodepoint(allocator, output, locale.digits[0]);
        }
        for (digits) |digit| {
            try appendCodepoint(allocator, output, locale.digits[digit - '0']);
        }
    }
    try recordField(
        allocator,
        fields,
        .exponent_integer,
        digits_start,
        output.items.len,
    );
}

fn formatScientificInto(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: *const Options,
    fields: ?*std.ArrayList(NumberFieldPosition),
    output: *std.ArrayList(u8),
) Error!void {
    if (fields) |list| list.clearRetainingCapacity();
    var locale_storage: data.Locale = undefined;
    const locale = resolveLocale(locale_name, options, &locale_storage);

    var base_style: Style = if (options.style == .scientific)
        options.base_style
    else
        options.style;
    if (options.currency != null and options.style == .scientific) {
        base_style = .currency;
    }
    if (base_style == .currency and options.currency_display == .name) {
        const code = options.currency orelse return error.MissingCurrency;
        var body: std.ArrayList(u8) = .empty;
        defer body.deinit(allocator);
        var body_fields: std.ArrayList(NumberFieldPosition) = .empty;
        defer body_fields.deinit(allocator);
        var body_options = options.*;
        body_options.style = .decimal;
        body_options.base_style = .decimal;
        body_options.currency = null;
        body_options.sign = .auto;
        try formatScientificInto(
            allocator,
            value,
            locale_name,
            &body_options,
            if (fields != null) &body_fields else null,
            &body,
        );
        const fraction_digits = options.max_fraction_digits orelse 3;
        const min_fraction = options.min_fraction_digits orelse 0;
        const category = compactCategory(
            locale_name,
            @abs(value),
            fraction_digits,
            min_fraction,
            0,
            options.rounding_mode,
        );
        try appendNamedCurrencyBody(
            allocator,
            body.items,
            body_fields.items,
            locale,
            options,
            code,
            category,
            value,
            fields,
            output,
        );
        return;
    }

    var display_text: []const u8 = "";
    var pattern: ?Pattern = null;
    var percent_symbol: []const u8 = "";
    var scaled_value = value;
    if (base_style == .currency) {
        const code = options.currency orelse return error.MissingCurrency;
        display_text = currencyDisplayText(
            locale,
            code,
            options.currency_display,
        );
        const pattern_text = currencyPatternText(locale, options, display_text);
        pattern = parsePatternCached(pattern_text) orelse
            return error.InvalidPattern;
    } else if (base_style == .percent) {
        percent_symbol = if (options.permille) "\u{2030}" else locale.percent;
        pattern = parsePatternCached(locale.percent_pattern) orelse
            return error.InvalidPattern;
        if (options.percent_scale) {
            scaled_value *= @floatFromInt(pattern.?.multiplier);
        }
    }

    const negative = isNegativeForSign(value, options.sign);
    const show_plus = showPlusForSign(value, negative, options.sign);

    if (std.math.isNan(value) or std.math.isInf(value)) {
        const is_nan = std.math.isNan(value);
        const neg_inf = !is_nan and negative;
        var use_negative_pattern = false;
        if (pattern) |pat| {
            use_negative_pattern = neg_inf and pat.has_negative;
            if (use_negative_pattern) {
                try appendAffix(
                    allocator,
                    output,
                    pat.negative_prefix,
                    locale,
                    display_text,
                    percent_symbol,
                    fields,
                    true,
                    pat.auto_currency_spacing,
                    false,
                );
            } else {
                if (neg_inf) {
                    const sign_start = output.items.len;
                    try appendShort(allocator, output, locale.minus);
                    try recordField(
                        allocator,
                        fields,
                        .sign,
                        sign_start,
                        output.items.len,
                    );
                } else if (!is_nan and show_plus) {
                    const sign_start = output.items.len;
                    try appendShort(allocator, output, locale.plus);
                    try recordField(
                        allocator,
                        fields,
                        .sign,
                        sign_start,
                        output.items.len,
                    );
                }
                try appendAffix(
                    allocator,
                    output,
                    pat.positive_prefix,
                    locale,
                    display_text,
                    percent_symbol,
                    fields,
                    true,
                    pat.auto_currency_spacing,
                    false,
                );
            }
        } else {
            if (neg_inf) {
                const sign_start = output.items.len;
                try appendShort(allocator, output, locale.minus);
                try recordField(
                    allocator,
                    fields,
                    .sign,
                    sign_start,
                    output.items.len,
                );
            } else if (!is_nan and show_plus) {
                const sign_start = output.items.len;
                try appendShort(allocator, output, locale.plus);
                try recordField(
                    allocator,
                    fields,
                    .sign,
                    sign_start,
                    output.items.len,
                );
            }
        }
        const value_start = output.items.len;
        try appendShort(
            allocator,
            output,
            if (is_nan) locale.nan else locale.infinity,
        );
        try recordField(
            allocator,
            fields,
            if (is_nan) .nan else .infinity,
            value_start,
            output.items.len,
        );
        if (pattern) |pat| {
            try appendAffix(
                allocator,
                output,
                if (use_negative_pattern)
                    pat.negative_suffix
                else
                    pat.positive_suffix,
                locale,
                display_text,
                percent_symbol,
                fields,
                false,
                pat.auto_currency_spacing,
                true,
            );
        }
        return;
    }

    var negative_pattern = false;
    if (pattern) |pat| {
        negative_pattern = negative and pat.has_negative;
        if (negative_pattern) {
            try appendAffix(
                allocator,
                output,
                pat.negative_prefix,
                locale,
                display_text,
                percent_symbol,
                fields,
                true,
                pat.auto_currency_spacing,
                true,
            );
        } else {
            if (negative) {
                const sign_start = output.items.len;
                try appendShort(allocator, output, locale.minus);
                try recordField(
                    allocator,
                    fields,
                    .sign,
                    sign_start,
                    output.items.len,
                );
            } else if (show_plus) {
                const sign_start = output.items.len;
                try appendShort(allocator, output, locale.plus);
                try recordField(
                    allocator,
                    fields,
                    .sign,
                    sign_start,
                    output.items.len,
                );
            }
            try appendAffix(
                allocator,
                output,
                pat.positive_prefix,
                locale,
                display_text,
                percent_symbol,
                fields,
                true,
                pat.auto_currency_spacing,
                true,
            );
        }
    } else if (negative) {
        const sign_start = output.items.len;
        try appendShort(allocator, output, locale.minus);
        try recordField(allocator, fields, .sign, sign_start, output.items.len);
    } else if (show_plus) {
        const sign_start = output.items.len;
        try appendShort(allocator, output, locale.plus);
        try recordField(allocator, fields, .sign, sign_start, output.items.len);
    }

    try formatScientificBodyInto(
        allocator,
        scaled_value,
        locale_name,
        locale,
        options,
        fields,
        output,
    );
    if (pattern) |pat| {
        try appendAffix(
            allocator,
            output,
            if (negative_pattern)
                pat.negative_suffix
            else
                pat.positive_suffix,
            locale,
            display_text,
            percent_symbol,
            fields,
            false,
            pat.auto_currency_spacing,
            true,
        );
    }
}

fn compactAffixRange(text: []const u8) struct { start: usize, end: usize } {
    var start: usize = 0;
    while (start < text.len) {
        if (text[start] == ' ' or text[start] == '\t') {
            start += 1;
            continue;
        }
        if (start + 1 < text.len and text[start] == 0xc2 and
            text[start + 1] == 0xa0)
        {
            start += 2;
            continue;
        }
        if (start + 2 < text.len and text[start] == 0xe2 and
            text[start + 1] == 0x80 and
            (text[start + 2] == 0xaf or text[start + 2] == 0x89))
        {
            start += 3;
            continue;
        }
        break;
    }
    var end = text.len;
    while (end > start) {
        if (text[end - 1] == ' ' or text[end - 1] == '\t') {
            end -= 1;
            continue;
        }
        if (end >= start + 2 and text[end - 2] == 0xc2 and
            text[end - 1] == 0xa0)
        {
            end -= 2;
            continue;
        }
        if (end >= start + 3 and text[end - 3] == 0xe2 and
            text[end - 2] == 0x80 and
            (text[end - 1] == 0xaf or text[end - 1] == 0x89))
        {
            end -= 3;
            continue;
        }
        break;
    }
    return .{ .start = start, .end = end };
}

fn appendCompactAffix(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    text: []const u8,
    fields: ?*std.ArrayList(NumberFieldPosition),
) Error!void {
    if (text.len == 0) return;
    const range = compactAffixRange(text);
    if (range.start > 0) {
        try appendShort(allocator, output, text[0..range.start]);
    }
    if (range.end > range.start) {
        const start = output.items.len;
        try appendShort(allocator, output, text[range.start..range.end]);
        try recordField(allocator, fields, .compact, start, output.items.len);
    }
    if (range.end < text.len) {
        try appendShort(allocator, output, text[range.end..]);
    }
}

fn appendNamedCurrencyBody(
    allocator: std.mem.Allocator,
    body: []const u8,
    body_fields: []const NumberFieldPosition,
    locale: *const data.Locale,
    options: *const Options,
    code: []const u8,
    category: plural.Category,
    value: f64,
    fields: ?*std.ArrayList(NumberFieldPosition),
    output: *std.ArrayList(u8),
) Error!void {
    const negative = isNegativeForSign(value, options.sign);
    const show_plus = showPlusForSign(value, negative, options.sign);
    if (negative) {
        const start = output.items.len;
        try appendShort(allocator, output, locale.minus);
        try recordField(allocator, fields, .sign, start, output.items.len);
    } else if (show_plus) {
        const start = output.items.len;
        try appendShort(allocator, output, locale.plus);
        try recordField(allocator, fields, .sign, start, output.items.len);
    }
    var name: []const u8 = code;
    if (currencyEntry(locale, code)) |entry| {
        name = entry.names[@intFromEnum(category)];
        if (name.len == 0) {
            name = entry.names[@intFromEnum(plural.Category.other)];
        }
        if (name.len == 0) name = code;
    }
    var unit_pattern = locale.currency_unit_patterns[@intFromEnum(category)];
    if (unit_pattern.len == 0) {
        unit_pattern = locale.currency_unit_patterns[
            @intFromEnum(plural.Category.other)
        ];
    }
    if (unit_pattern.len == 0) unit_pattern = "{0} {1}";
    var index: usize = 0;
    while (index < unit_pattern.len) {
        if (unit_pattern[index] == '{' and index + 2 < unit_pattern.len and
            unit_pattern[index + 2] == '}')
        {
            switch (unit_pattern[index + 1]) {
                '0' => {
                    const body_start = output.items.len;
                    try appendShort(allocator, output, body);
                    if (fields) |list| {
                        for (body_fields) |position| {
                            try list.append(allocator, .{
                                .field = position.field,
                                .start = position.start + body_start,
                                .end = position.end + body_start,
                            });
                        }
                    }
                    index += 3;
                    continue;
                },
                '1' => {
                    const name_start = output.items.len;
                    try appendShort(allocator, output, name);
                    try recordField(
                        allocator,
                        fields,
                        .currency,
                        name_start,
                        output.items.len,
                    );
                    index += 3;
                    continue;
                },
                else => {},
            }
        }
        try output.append(allocator, unit_pattern[index]);
        index += 1;
    }
}

fn appendAffixedBody(
    allocator: std.mem.Allocator,
    body: []const u8,
    body_fields: []const NumberFieldPosition,
    locale: *const data.Locale,
    options: *const Options,
    value: f64,
    fields: ?*std.ArrayList(NumberFieldPosition),
    output: *std.ArrayList(u8),
) Error!void {
    const base_style: Style = switch (options.style) {
        .compact, .scientific => options.base_style,
        else => options.style,
    };
    const is_currency = base_style == .currency or options.currency != null;
    const is_percent = base_style == .percent or options.style == .percent;
    if (!is_currency and !is_percent) {
        const body_start = output.items.len;
        try appendShort(allocator, output, body);
        if (fields) |list| {
            for (body_fields) |position| {
                try list.append(allocator, .{
                    .field = position.field,
                    .start = position.start + body_start,
                    .end = position.end + body_start,
                });
            }
        }
        return;
    }
    var display_text: []const u8 = "";
    var pattern_text: []const u8 = "";
    if (is_currency) {
        const code = options.currency orelse return error.MissingCurrency;
        display_text = currencyDisplayText(
            locale,
            code,
            options.currency_display,
        );
        pattern_text = currencyPatternText(locale, options, display_text);
    } else {
        pattern_text = locale.percent_pattern;
    }
    const pattern = parsePatternCached(pattern_text) orelse
        return error.InvalidPattern;
    const percent_symbol = if (options.permille)
        "\u{2030}"
    else
        locale.percent;
    const negative = isNegativeForSign(value, options.sign);
    const show_plus = showPlusForSign(value, negative, options.sign);
    // Compact currency keeps the sign outside the affixes when a compact
    // pattern actually compacted the magnitude; below 1000 ICU falls back to
    // the locale's negative currency subpattern.
    const compact_outside_sign = options.style == .compact and
        @abs(value) >= 1000;
    const negative_pattern = negative and pattern.has_negative and
        !compact_outside_sign;
    if (negative_pattern) {
        try appendAffix(
            allocator,
            output,
            pattern.negative_prefix,
            locale,
            display_text,
            percent_symbol,
            fields,
            true,
            pattern.auto_currency_spacing,
            true,
        );
    } else {
        if (negative) {
            const sign_start = output.items.len;
            try appendShort(allocator, output, locale.minus);
            try recordField(
                allocator,
                fields,
                .sign,
                sign_start,
                output.items.len,
            );
        } else if (show_plus) {
            const sign_start = output.items.len;
            try appendShort(allocator, output, locale.plus);
            try recordField(
                allocator,
                fields,
                .sign,
                sign_start,
                output.items.len,
            );
        }
        try appendAffix(
            allocator,
            output,
            pattern.positive_prefix,
            locale,
            display_text,
            percent_symbol,
            fields,
            true,
            pattern.auto_currency_spacing,
            true,
        );
    }
    const body_start = output.items.len;
    try appendShort(allocator, output, body);
    if (fields) |list| {
        for (body_fields) |position| {
            try list.append(allocator, .{
                .field = position.field,
                .start = position.start + body_start,
                .end = position.end + body_start,
            });
        }
    }
    if (negative_pattern) {
        try appendAffix(
            allocator,
            output,
            pattern.negative_suffix,
            locale,
            display_text,
            percent_symbol,
            fields,
            false,
            pattern.auto_currency_spacing,
            true,
        );
    } else {
        try appendAffix(
            allocator,
            output,
            pattern.positive_suffix,
            locale,
            display_text,
            percent_symbol,
            fields,
            false,
            pattern.auto_currency_spacing,
            true,
        );
    }
}

fn formatCompactFallbackInto(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: *const Options,
    fields: ?*std.ArrayList(NumberFieldPosition),
    output: *std.ArrayList(u8),
) Error!void {
    var fallback_options = options.*;
    fallback_options.style = .decimal;
    fallback_options.base_style = .decimal;
    if (options.grouping == .auto) {
        fallback_options.grouping = .min2;
    }
    if (options.skeleton and options.min_fraction_digits == null and
        options.max_fraction_digits == null)
    {
        fallback_options.min_fraction_digits = 0;
        fallback_options.max_fraction_digits = compactSkeletonDigits(value);
    } else {
        // Compact notation defaults to integer formatting when no compact
        // pattern applies (for example de 1500 -> "1500").
        if (options.min_fraction_digits == null) {
            fallback_options.min_fraction_digits = 0;
        }
        if (options.max_fraction_digits == null) {
            fallback_options.max_fraction_digits = 0;
        }
    }
    try formatStandardInto(
        allocator,
        value,
        null,
        locale_name,
        &fallback_options,
        fields,
        null,
        output,
    );
}

fn formatCompactAlloc(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: *const Options,
    fields: ?*std.ArrayList(NumberFieldPosition),
) Error![]u8 {
    // Compact results are short; build them on the stack and allocate the
    // returned slice exactly once.
    var stack: [256]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&stack);
    var output = std.ArrayList(u8).empty;
    output.ensureTotalCapacity(fixed.allocator(), 64) catch {};
    formatCompactInto(
        fixed.allocator(),
        value,
        locale_name,
        options,
        fields,
        &output,
    ) catch |err| switch (err) {
        error.OutOfMemory => {
            var owned = std.ArrayList(u8).empty;
            errdefer owned.deinit(allocator);
            try formatCompactInto(
                allocator,
                value,
                locale_name,
                options,
                fields,
                &owned,
            );
            return owned.toOwnedSlice(allocator);
        },
        else => return err,
    };
    return allocator.dupe(u8, output.items);
}

fn formatCompactInto(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: *const Options,
    fields: ?*std.ArrayList(NumberFieldPosition),
    output: *std.ArrayList(u8),
) Error!void {
    if (fields) |list| list.clearRetainingCapacity();
    const base_style: Style = if (options.style == .compact)
        options.base_style
    else
        options.style;
    if (options.currency != null or base_style == .currency) {
        const code = options.currency orelse return error.MissingCurrency;
        var body: std.ArrayList(u8) = .empty;
        defer body.deinit(allocator);
        var body_fields: std.ArrayList(NumberFieldPosition) = .empty;
        defer body_fields.deinit(allocator);
        var inner_options = options.*;
        inner_options.currency = null;
        inner_options.base_style = .decimal;
        inner_options.percent_scale = false;
        inner_options.sign = .auto;
        inner_options.compact_style = .short;
        try formatCompactInto(
            allocator,
            @abs(value),
            locale_name,
            &inner_options,
            if (fields != null) &body_fields else null,
            &body,
        );
        var locale_storage: data.Locale = undefined;
        const locale = resolveLocale(locale_name, options, &locale_storage);
        if (options.currency_display == .name) {
            const category = misc.pluralCategory(locale_name, @abs(value));
            try appendNamedCurrencyBody(
                allocator,
                body.items,
                body_fields.items,
                locale,
                options,
                code,
                category,
                value,
                fields,
                output,
            );
            return;
        }
        try appendAffixedBody(
            allocator,
            body.items,
            body_fields.items,
            locale,
            options,
            value,
            fields,
            output,
        );
        return;
    }
    if (base_style == .percent) {
        const scaled = if (options.percent_scale) value * 100.0 else value;
        var body: std.ArrayList(u8) = .empty;
        defer body.deinit(allocator);
        var body_fields: std.ArrayList(NumberFieldPosition) = .empty;
        defer body_fields.deinit(allocator);
        var inner_options = options.*;
        inner_options.base_style = .decimal;
        inner_options.percent_scale = false;
        inner_options.sign = .auto;
        try formatCompactInto(
            allocator,
            @abs(scaled),
            locale_name,
            &inner_options,
            if (fields != null) &body_fields else null,
            &body,
        );
        var locale_storage: data.Locale = undefined;
        const locale = resolveLocale(locale_name, options, &locale_storage);
        try appendAffixedBody(
            allocator,
            body.items,
            body_fields.items,
            locale,
            options,
            value,
            fields,
            output,
        );
        return;
    }
    const magnitude = @abs(value);
    if (!std.math.isFinite(value) or magnitude < 1000) {
        try formatCompactFallbackInto(
            allocator,
            value,
            locale_name,
            options,
            fields,
            output,
        );
        return;
    }
    var locale_storage: data.Locale = undefined;
    const locale = resolveLocale(locale_name, options, &locale_storage);
    const table = switch (options.compact_style) {
        .short => locale.compact_short,
        .long => locale.compact_long,
    };

    var chosen: ?usize = null;
    var index: usize = 0;
    while (index < compact_magnitudes.len and
        @as(f64, @floatFromInt(compact_magnitudes[index])) <= magnitude) : (index += 1)
    {
        if (compactUsable(table[index])) chosen = index;
    }
    const chosen_index = chosen orelse {
        try formatCompactFallbackInto(
            allocator,
            value,
            locale_name,
            options,
            fields,
            output,
        );
        return;
    };
    const entry = table[chosen_index];

    var reference: []const u8 = entry.patterns[@intFromEnum(plural.Category.other)];
    if (reference.len == 0) {
        for (entry.patterns) |pattern| {
            if (pattern.len != 0) {
                reference = pattern;
                break;
            }
        }
    }
    const format_info = parseCompactFormat(reference) orelse {
        if (entry.exact_one.len != 0 and
            magnitude == @as(f64, @floatFromInt(compact_magnitudes[chosen_index])))
        {
            try appendShort(allocator, output, entry.exact_one);
            return;
        }
        try formatCompactFallbackInto(
            allocator,
            value,
            locale_name,
            options,
            fields,
            output,
        );
        return;
    };

    var divisor = compact_magnitudes[chosen_index];
    var digits: u8 = 1;
    while (digits < format_info.int_digits) : (digits += 1) divisor /= 10;
    const scaled = value / @as(f64, @floatFromInt(divisor));
    if (scaled == 1 and entry.exact_one.len != 0) {
        try appendShort(allocator, output, entry.exact_one);
        return;
    }

    var fraction_digits = format_info.fraction_digits;
    var min_fraction_digits = format_info.fraction_digits;
    if (options.skeleton and options.min_fraction_digits == null and
        options.max_fraction_digits == null)
    {
        fraction_digits = compactSkeletonDigits(scaled);
        min_fraction_digits = 0;
    } else if (!options.skeleton and
        options.min_fraction_digits == null and
        options.max_fraction_digits == null)
    {
        // ICU's compact decimal style keeps at least two significant digits
        // of the scaled mantissa: 1200 -> 1.2K, 12345 -> 12K, 123456 -> 123K.
        const int_digits: u8 = @intCast(format_info.int_digits);
        fraction_digits = if (int_digits < 2) 2 - int_digits else 0;
    } else {
        if (options.max_fraction_digits) |maximum| {
            fraction_digits = maximum;
        }
        if (options.min_fraction_digits) |minimum| {
            min_fraction_digits = minimum;
        }
    }
    if (min_fraction_digits > fraction_digits) {
        fraction_digits = min_fraction_digits;
    }
    const category = compactCategory(
        locale_name,
        scaled,
        fraction_digits,
        if (options.skeleton) 0 else format_info.fraction_digits,
        @intCast(chosen_index + 3),
        options.rounding_mode,
    );
    var pattern = entry.patterns[@intFromEnum(category)];
    if (pattern.len == 0) pattern = entry.patterns[@intFromEnum(plural.Category.other)];
    const info = parseCompactFormat(pattern) orelse {
        if (pattern.len != 0) {
            try appendShort(allocator, output, pattern);
            return;
        }
        try formatCompactFallbackInto(
            allocator,
            value,
            locale_name,
            options,
            fields,
            output,
        );
        return;
    };
    if (info.end == pattern.len) {
        // The locale writes this magnitude in full.
        try formatCompactFallbackInto(
            allocator,
            value,
            locale_name,
            options,
            fields,
            output,
        );
        return;
    }

    const negative = isNegativeForSign(value, options.sign);
    const show_plus = showPlusForSign(value, negative, options.sign);
    if (negative) {
        const sign_start = output.items.len;
        try appendShort(allocator, output, locale.minus);
        try recordField(allocator, fields, .sign, sign_start, output.items.len);
    } else if (show_plus) {
        const sign_start = output.items.len;
        try appendShort(allocator, output, locale.plus);
        try recordField(allocator, fields, .sign, sign_start, output.items.len);
    }
    try appendCompactAffix(allocator, output, pattern[0..info.start], fields);
    var number_fields: std.ArrayList(NumberFieldPosition) = .empty;
    defer number_fields.deinit(allocator);
    try formatStandardInto(
        allocator,
        @abs(scaled),
        locale,
        locale_name,
        &.{
            .style = .decimal,
            .min_fraction_digits = min_fraction_digits,
            .max_fraction_digits = fraction_digits,
            .min_significant_digits = options.min_significant_digits,
            .max_significant_digits = options.max_significant_digits,
            .use_grouping = false,
            .rounding_mode = options.rounding_mode,
            .sign = .auto,
        },
        if (fields != null) &number_fields else null,
        null,
        output,
    );
    if (fields) |list| try list.appendSlice(allocator, number_fields.items);
    try appendCompactAffix(allocator, output, pattern[info.end..], fields);
}

const SignificantDigits = struct {
    magnitude: f64,
    min_fraction: u8,
    max_fraction: u8,
};

/// Round a magnitude to `max_significant` significant digits and derive the
/// fraction-digit window that preserves `min_significant` trailing zeros.
fn significantDigits(
    value: f64,
    min_significant: u8,
    max_significant: u8,
    rounding_mode: RoundingMode,
    negative: bool,
) SignificantDigits {
    var exponent: i32 = 0;
    if (value != 0 and std.math.isFinite(value)) {
        exponent = @intFromFloat(@floor(@log10(value)));
    }
    const max_fraction_signed: i32 = @as(i32, max_significant) - 1 - exponent;
    const min_fraction_signed: i32 = @as(i32, min_significant) - 1 - exponent;
    const max_fraction: u8 = @intCast(std.math.clamp(
        max_fraction_signed,
        0,
        9,
    ));
    const min_fraction: u8 = @intCast(std.math.clamp(
        min_fraction_signed,
        0,
        @as(i32, max_fraction),
    ));
    var rounded = value;
    if (max_fraction_signed < 0) {
        const scale = pow10Signed(-max_fraction_signed);
        rounded = roundMagnitude(
            value / scale,
            0,
            rounding_mode,
            negative,
        ) * scale;
    } else {
        rounded = roundMagnitude(
            value,
            max_fraction,
            rounding_mode,
            negative,
        );
    }
    return .{
        .magnitude = rounded,
        .min_fraction = min_fraction,
        .max_fraction = max_fraction,
    };
}

fn compactSkeletonDigits(value: f64) u8 {
    const magnitude = @abs(value);
    if (magnitude < 1) return 2;
    var count: u8 = 0;
    var threshold: f64 = 1;
    while (count < 10 and magnitude >= threshold) : ({
        count += 1;
        threshold *= 10;
    }) {}
    if (count >= 2) return 0;
    return 2 - count;
}

/// Wrap an already formatted number in the locale's currency affixes.
fn wrapCurrencyAlloc(
    allocator: std.mem.Allocator,
    number_text: []const u8,
    locale: *const data.Locale,
    options: *const Options,
    negative: bool,
    magnitude: f64,
) Error![]u8 {
    const code = options.currency orelse return error.MissingCurrency;
    const display = if (options.currency_display == .name)
        CurrencyDisplay.symbol
    else
        options.currency_display;
    const display_text = currencyDisplayText(locale, code, display);
    const pattern_text = currencyPatternText(locale, options, display_text);
    const pattern = parsePatternCached(pattern_text) orelse
        return error.InvalidPattern;
    var output = std.ArrayList(u8).empty;
    errdefer output.deinit(allocator);
    // Compact currency notation applies the sign outside the currency
    // affixes, except for the plain fallback below 1000, where ICU uses the
    // locale's negative currency subpattern.
    const negative_pattern = negative and pattern.has_negative and
        magnitude < 1000;
    if (negative_pattern) {
        try appendAffix(
            allocator,
            &output,
            pattern.negative_prefix,
            locale,
            display_text,
            locale.percent,
            null,
            true,

            pattern.auto_currency_spacing,

            true,
        );
    } else {
        if (negative) {
            try appendShort(allocator, &output, locale.minus);
        } else if (options.sign != .auto and options.sign != .accounting and
            (options.sign != .except_zero or
                !std.mem.eql(u8, number_text, "0")))
        {
            try appendShort(allocator, &output, locale.plus);
        }
        try appendAffix(
            allocator,
            &output,
            pattern.positive_prefix,
            locale,
            display_text,
            locale.percent,
            null,
            true,

            pattern.auto_currency_spacing,

            true,
        );
    }
    try appendShort(allocator, &output, number_text);
    if (negative_pattern) {
        try appendAffix(
            allocator,
            &output,
            pattern.negative_suffix,
            locale,
            display_text,
            locale.percent,
            null,
            false,

            pattern.auto_currency_spacing,

            true,
        );
    } else {
        try appendAffix(
            allocator,
            &output,
            pattern.positive_suffix,
            locale,
            display_text,
            locale.percent,
            null,
            false,

            pattern.auto_currency_spacing,

            true,
        );
    }
    return output.toOwnedSlice(allocator);
}

fn compactFallback(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: *const Options,
) Error![]u8 {
    var fallback_options = options.*;
    fallback_options.style = .decimal;
    fallback_options.use_grouping = false;
    if (options.skeleton and options.min_fraction_digits == null and
        options.max_fraction_digits == null)
    {
        fallback_options.min_fraction_digits = 0;
        fallback_options.max_fraction_digits = compactSkeletonDigits(value);
    }
    return formatStandardAlloc(
        allocator,
        value,
        locale_name,
        &fallback_options,
        null,
        null,
    );
}

fn decimalFallback(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: *const Options,
) Error![]u8 {
    var fallback_options = options.*;
    fallback_options.style = .decimal;
    return formatStandardAlloc(
        allocator,
        value,
        locale_name,
        &fallback_options,
        null,
        null,
    );
}

fn appendCodepoint(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    codepoint: u21,
) Error!void {
    var buffer: [4]u8 = undefined;
    const length = std.unicode.utf8Encode(codepoint, &buffer) catch
        return error.InvalidPattern;
    try appendShort(allocator, output, buffer[0..length]);
}

fn currencyDigits(code: []const u8) u8 {
    return currencies.fractionDigits(code);
}

fn currencyCashDigits(code: []const u8) u8 {
    return currencies.cashFractionDigits(code);
}

fn currencyCashRounding(code: []const u8) u8 {
    return currencies.cashRounding(code);
}

fn currencyEntry(locale: *const data.Locale, code: []const u8) ?currencies.Entry {
    return currencies.find(locale.id, code);
}

fn currencyDisplayText(
    locale: *const data.Locale,
    code: []const u8,
    display: CurrencyDisplay,
) []const u8 {
    if (display == .code) return code;
    if (display == .hidden) return "";
    if (display == .narrow_symbol) {
        if (currencies.findNarrowSymbol(locale.id, code)) |symbol| {
            if (symbol.len != 0) return symbol;
            return code;
        }
        if (currencies.hasLocale(locale.id)) return code;
        const fallback = currencySymbol(code);
        return if (fallback.len != 0) fallback else code;
    }
    if (currencies.findSymbol(locale.id, code)) |symbol| {
        if (symbol.len != 0) return symbol;
        // The locale resolves the currency but defines no standard symbol,
        // so ICU falls back to the ISO code instead of borrowing another
        // locale's symbol.
        return code;
    }
    if (currencies.hasLocale(locale.id)) return code;
    const fallback = currencySymbol(code);
    return if (fallback.len != 0) fallback else code;
}

fn currencyPatternText(
    locale: *const data.Locale,
    options: *const Options,
    display_text: []const u8,
) []const u8 {
    const base = if (options.accounting)
        locale.currency_accounting_pattern
    else
        locale.currency_pattern;
    const alpha = if (options.accounting)
        locale.currency_accounting_alpha_pattern
    else
        locale.currency_alpha_pattern;
    if (alpha.len != 0 and isAlphaNextToNumber(base, display_text)) {
        return alpha;
    }
    return base;
}

/// True when the currency symbol adjacent to the number in `pattern` is a
/// Unicode letter, which selects CLDR's alphaNextToNumber variant.
fn isAlphaNextToNumber(pattern: []const u8, symbol: []const u8) bool {
    if (symbol.len == 0) return false;
    const symbol_start = std.mem.indexOf(u8, pattern, "\xc2\xa4");
    const number_start = std.mem.indexOfScalar(u8, pattern, '0');
    const prefix = symbol_start != null and
        (number_start == null or symbol_start.? < number_start.?);
    const codepoint = if (prefix)
        lastCodepoint(symbol)
    else
        firstCodepoint(symbol);
    return if (codepoint) |cp| properties.isLetter(cp) else false;
}

fn firstCodepoint(text: []const u8) ?u21 {
    if (text.len == 0) return null;
    const length = std.unicode.utf8ByteSequenceLength(text[0]) catch return null;
    if (length > text.len) return null;
    return std.unicode.utf8Decode(text[0..length]) catch null;
}

fn lastCodepoint(text: []const u8) ?u21 {
    var index = text.len;
    while (index > 0) {
        index -= 1;
        if (text[index] & 0xc0 != 0x80) {
            return std.unicode.utf8Decode(text[index..]) catch null;
        }
    }
    return null;
}

fn formatCurrencyNameAlloc(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: *const Options,
    locale: *const data.Locale,
    code: []const u8,
    fields: ?*std.ArrayList(NumberFieldPosition),
) Error![]u8 {
    // The unit pattern, number, and name fit a stack buffer for ordinary
    // values, so the caller-owned slice costs one exact allocation.
    var stack: [256]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&stack);
    var output = std.ArrayList(u8).empty;
    output.ensureTotalCapacity(fixed.allocator(), 64) catch {};
    formatCurrencyNameInto(
        fixed.allocator(),
        value,
        locale_name,
        options,
        locale,
        code,
        fields,
        &output,
    ) catch |err| switch (err) {
        error.OutOfMemory => {
            var owned = std.ArrayList(u8).empty;
            errdefer owned.deinit(allocator);
            try formatCurrencyNameInto(
                allocator,
                value,
                locale_name,
                options,
                locale,
                code,
                fields,
                &owned,
            );
            return owned.toOwnedSlice(allocator);
        },
        else => return err,
    };
    return allocator.dupe(u8, output.items);
}

fn formatCurrencyNameInto(
    allocator: std.mem.Allocator,
    value: f64,
    locale_name: []const u8,
    options: *const Options,
    locale: *const data.Locale,
    code: []const u8,
    fields: ?*std.ArrayList(NumberFieldPosition),
    output: *std.ArrayList(u8),
) Error!void {
    if (fields) |list| list.clearRetainingCapacity();
    const fraction_digits = options.max_fraction_digits orelse
        currencyDigits(code);
    const min_fraction = options.min_fraction_digits orelse fraction_digits;
    const magnitude = @abs(value);
    const negative = isNegativeForSign(value, options.sign);
    const show_plus = showPlusForSign(value, negative, options.sign);

    const finite = std.math.isFinite(value);
    const category: plural.Category = if (!finite)
        .other
    else
        compactCategory(
            locale_name,
            magnitude,
            fraction_digits,
            min_fraction,
            0,
            options.rounding_mode,
        );
    var name: []const u8 = code;
    if (currencyEntry(locale, code)) |entry| {
        name = entry.names[@intFromEnum(category)];
        if (name.len == 0) {
            name = entry.names[@intFromEnum(plural.Category.other)];
        }
        if (name.len == 0) name = code;
    }

    var unit_pattern = locale.currency_unit_patterns[@intFromEnum(category)];
    if (unit_pattern.len == 0) {
        unit_pattern = locale.currency_unit_patterns[@intFromEnum(plural.Category.other)];
    }
    if (unit_pattern.len == 0) unit_pattern = "{0} {1}";

    // The number is formatted directly at its placeholder, so the unit
    // pattern, the number, and the currency name share one output.
    if (negative) {
        const sign_start = output.items.len;
        try appendShort(allocator, output, locale.minus);
        try recordField(allocator, fields, .sign, sign_start, output.items.len);
    } else if (show_plus) {
        const sign_start = output.items.len;
        try appendShort(allocator, output, locale.plus);
        try recordField(allocator, fields, .sign, sign_start, output.items.len);
    }
    var index: usize = 0;
    while (index < unit_pattern.len) {
        if (unit_pattern[index] == '{' and index + 2 < unit_pattern.len and
            unit_pattern[index + 2] == '}')
        {
            switch (unit_pattern[index + 1]) {
                '0' => {
                    if (std.math.isNan(value)) {
                        const start = output.items.len;
                        try appendShort(allocator, output, locale.nan);
                        try recordField(allocator, fields, .nan, start, output.items.len);
                    } else if (std.math.isInf(value)) {
                        const start = output.items.len;
                        try appendShort(allocator, output, locale.infinity);
                        try recordField(allocator, fields, .infinity, start, output.items.len);
                    } else {
                        var inner_fields: std.ArrayList(NumberFieldPosition) = .empty;
                        defer inner_fields.deinit(allocator);
                        try formatStandardInto(
                            allocator,
                            magnitude,
                            locale,
                            locale_name,
                            &.{
                                .style = .decimal,
                                .min_fraction_digits = min_fraction,
                                .max_fraction_digits = fraction_digits,
                                .use_grouping = options.use_grouping,
                                .grouping = options.grouping,
                                .rounding_mode = options.rounding_mode,
                                .integer_min_digits = options.integer_min_digits,
                                .integer_max_digits = options.integer_max_digits,
                                .min_significant_digits = options.min_significant_digits,
                                .max_significant_digits = options.max_significant_digits,
                                .rounding_increment_mantissa = options.rounding_increment_mantissa,
                                .rounding_increment_magnitude = options.rounding_increment_magnitude,
                                .sign = .auto,
                            },
                            if (fields != null) &inner_fields else null,
                            null,
                            output,
                        );
                        if (fields) |list| {
                            try list.appendSlice(allocator, inner_fields.items);
                        }
                    }
                    index += 3;
                    continue;
                },
                '1' => {
                    const name_start = output.items.len;
                    try appendShort(allocator, output, name);
                    try recordField(allocator, fields, .currency, name_start, output.items.len);
                    index += 3;
                    continue;
                },
                else => {},
            }
        }
        try output.append(allocator, unit_pattern[index]);
        index += 1;
    }
}

fn replaceTwoPlaceholdersAlloc(
    allocator: std.mem.Allocator,
    pattern: []const u8,
    first: []const u8,
    second: []const u8,
) Error![]u8 {
    var output = std.ArrayList(u8).empty;
    errdefer output.deinit(allocator);
    var index: usize = 0;
    while (index < pattern.len) {
        if (pattern[index] == '{' and index + 2 < pattern.len and
            pattern[index + 2] == '}')
        {
            switch (pattern[index + 1]) {
                '0' => {
                    try appendShort(allocator, &output, first);
                    index += 3;
                    continue;
                },
                '1' => {
                    try appendShort(allocator, &output, second);
                    index += 3;
                    continue;
                },
                else => {},
            }
        }
        try output.append(allocator, pattern[index]);
        index += 1;
    }
    return output.toOwnedSlice(allocator);
}

fn formatPartsInto(
    allocator: std.mem.Allocator,
    integer_digits: []const u8,
    fraction_digits: []const u8,
    min_fraction: u8,
    negative: bool,
    show_plus: bool,
    pattern: Pattern,
    locale: *const data.Locale,
    currency_display: []const u8,
    use_grouping: bool,
    grouping: GroupingMode,
    min_integer_digits: u8,
    max_integer_digits: u8,
    percent_symbol: []const u8,
    fields: ?*std.ArrayList(NumberFieldPosition),
    output: *std.ArrayList(u8),
) Error!void {
    if (fields) |list| list.clearRetainingCapacity();
    var fraction_len = fraction_digits.len;
    while (fraction_len > min_fraction and
        fraction_digits[fraction_len - 1] == '0')
    {
        fraction_len -= 1;
    }

    var padded: [64]u8 = undefined;
    var digits = integer_digits;
    if (max_integer_digits != 0 and digits.len > max_integer_digits) {
        digits = digits[digits.len - max_integer_digits ..];
    }
    if (digits.len < min_integer_digits and
        min_integer_digits <= padded.len)
    {
        const pad = min_integer_digits - digits.len;
        @memset(padded[0..pad], '0');
        @memcpy(padded[pad..][0..digits.len], digits);
        digits = padded[0 .. pad + digits.len];
    }

    // Most locales use ASCII digits; append whole digit slices instead of
    // encoding one scalar per digit.
    const plain_digits = hasAsciiDigits(locale);

    const negative_pattern = negative and pattern.has_negative;
    if (negative_pattern) {
        try appendAffix(
            allocator,
            output,
            pattern.negative_prefix,
            locale,
            currency_display,
            percent_symbol,
            fields,
            true,

            pattern.auto_currency_spacing,

            true,
        );
    } else {
        if (negative) {
            const start = output.items.len;
            try appendShort(allocator, output, locale.minus);
            try recordField(allocator, fields, .sign, start, output.items.len);
        }
        if (show_plus) {
            const start = output.items.len;
            try appendShort(allocator, output, locale.plus);
            try recordField(allocator, fields, .sign, start, output.items.len);
        }
        try appendAffix(
            allocator,
            output,
            pattern.positive_prefix,
            locale,
            currency_display,
            percent_symbol,
            fields,
            true,

            pattern.auto_currency_spacing,

            true,
        );
    }

    try appendGroupedDigits(
        allocator,
        output,
        digits,
        pattern,
        locale,
        plain_digits,
        use_grouping,
        grouping,
        fields,
    );

    if (fraction_len > 0) {
        const decimal_start = output.items.len;
        try appendShort(allocator, output, locale.decimal);
        try recordField(
            allocator,
            fields,
            .decimal_separator,
            decimal_start,
            output.items.len,
        );
        const fraction_start = output.items.len;
        if (plain_digits) {
            try appendShort(allocator, output, fraction_digits[0..fraction_len]);
        } else {
            for (fraction_digits[0..fraction_len]) |byte| {
                try appendDigit(allocator, output, byte - '0', locale);
            }
        }
        try recordField(
            allocator,
            fields,
            .fraction,
            fraction_start,
            output.items.len,
        );
    }

    if (negative_pattern) {
        try appendAffix(
            allocator,
            output,
            pattern.negative_suffix,
            locale,
            currency_display,
            percent_symbol,
            fields,
            false,

            pattern.auto_currency_spacing,

            true,
        );
    } else {
        try appendAffix(
            allocator,
            output,
            pattern.positive_suffix,
            locale,
            currency_display,
            percent_symbol,
            fields,
            false,

            pattern.auto_currency_spacing,

            true,
        );
    }
}

const Pattern = struct {
    positive_prefix: []const u8,
    positive_suffix: []const u8,
    negative_prefix: []const u8,
    negative_suffix: []const u8,
    has_negative: bool,
    integer_min: u8,
    fraction_min: u8,
    fraction_max: u8,
    group_primary: u8,
    group_secondary: u8,
    multiplier: u16,
    auto_currency_spacing: bool = true,
};

const Subpattern = struct {
    prefix: []const u8,
    suffix: []const u8,
    integer_min: u8,
    fraction_min: u8,
    fraction_max: u8,
    group_primary: u8,
    group_secondary: u8,
};

/// Last parsed pattern on this thread. Locale patterns are immutable
/// generated slices, so pointer equality is a sufficient cache key and
/// avoids re-scanning the pattern on every format call.
threadlocal var cached_pattern_text: ?[]const u8 = null;
threadlocal var cached_pattern: Pattern = undefined;

/// Last parsed skeleton on this thread. Callers pass the same skeleton
/// literal for repeated formats, so pointer equality answers the common
/// case without re-tokenizing the string.
threadlocal var cached_skeleton_text: ?[]const u8 = null;
threadlocal var cached_skeleton_options: Options = undefined;

fn parseSkeletonCached(skeleton: []const u8) Error!Options {
    if (cached_skeleton_text) |cached| {
        if (cached.ptr == skeleton.ptr and cached.len == skeleton.len) {
            return cached_skeleton_options;
        }
    }
    const options = try parseSkeleton(skeleton);
    cached_skeleton_text = skeleton;
    cached_skeleton_options = options;
    return options;
}

fn parsePatternCached(text: []const u8) ?Pattern {
    if (cached_pattern_text) |cached| {
        if (cached.ptr == text.ptr and cached.len == text.len) {
            return cached_pattern;
        }
    }
    const pattern = parsePattern(text) orelse return null;
    cached_pattern_text = text;
    cached_pattern = pattern;
    return pattern;
}

fn parsePattern(text: []const u8) ?Pattern {
    var positive = text;
    var negative: ?[]const u8 = null;
    var in_quote = false;
    var index: usize = 0;
    while (index < text.len) : (index += 1) {
        const byte = text[index];
        if (byte == '\'') {
            if (index + 1 < text.len and text[index + 1] == '\'') {
                index += 1;
                continue;
            }
            in_quote = !in_quote;
            continue;
        }
        if (!in_quote and byte == ';') {
            positive = text[0..index];
            negative = text[index + 1 ..];
            break;
        }
    }

    const positive_part = parseSubpattern(positive) orelse return null;
    const negative_part = if (negative) |value| parseSubpattern(value) else null;

    return .{
        .positive_prefix = positive_part.prefix,
        .positive_suffix = positive_part.suffix,
        .negative_prefix = if (negative_part) |part| part.prefix else "",
        .negative_suffix = if (negative_part) |part| part.suffix else "",
        .has_negative = negative_part != null,
        .integer_min = positive_part.integer_min,
        .fraction_min = positive_part.fraction_min,
        .fraction_max = positive_part.fraction_max,
        .group_primary = positive_part.group_primary,
        .group_secondary = positive_part.group_secondary,
        .multiplier = scanMultiplier(text),
    };
}

fn parseSubpattern(text: []const u8) ?Subpattern {
    var start: ?usize = null;
    var end: ?usize = null;
    for (text, 0..) |byte, index| {
        if (byte == '#' or byte == '0') {
            if (start == null) start = index;
            end = index;
        }
    }
    const first = start orelse return null;
    const last = end.?;
    const prefix = text[0..first];
    const suffix = text[last + 1 ..];
    const numeric = text[first .. last + 1];

    var dot: ?usize = null;
    for (numeric, 0..) |byte, index| {
        if (byte == '.') {
            dot = index;
            break;
        }
    }
    const integer_part = if (dot) |position| numeric[0..position] else numeric;
    const fraction_part = if (dot) |position| numeric[position + 1 ..] else "";

    var integer_min: u8 = 0;
    var digit_count: u8 = 0;
    var commas: [8]u8 = undefined;
    var comma_count: usize = 0;
    for (integer_part) |byte| {
        if (byte == '0') integer_min += 1;
        if (byte == '#') {}
        if (byte == ',') {
            if (comma_count < commas.len) {
                commas[comma_count] = digit_count;
                comma_count += 1;
            }
            continue;
        }
        if (byte == '#' or byte == '0') digit_count += 1;
    }

    var group_primary: u8 = 0;
    var group_secondary: u8 = 0;
    if (comma_count > 0) {
        group_primary = digit_count - commas[comma_count - 1];
        group_secondary = if (comma_count > 1)
            commas[comma_count - 1] - commas[comma_count - 2]
        else
            group_primary;
    }

    var fraction_min: u8 = 0;
    var fraction_max: u8 = 0;
    for (fraction_part) |byte| {
        if (byte == '0') {
            fraction_min += 1;
            fraction_max += 1;
        } else if (byte == '#') {
            fraction_max += 1;
        }
    }

    return .{
        .prefix = prefix,
        .suffix = suffix,
        .integer_min = @max(integer_min, 1),
        .fraction_min = fraction_min,
        .fraction_max = fraction_max,
        .group_primary = group_primary,
        .group_secondary = group_secondary,
    };
}

fn scanMultiplier(text: []const u8) u16 {
    var in_quote = false;
    var index: usize = 0;
    while (index < text.len) : (index += 1) {
        const byte = text[index];
        if (byte == '\'') {
            if (index + 1 < text.len and text[index + 1] == '\'') {
                index += 1;
                continue;
            }
            in_quote = !in_quote;
            continue;
        }
        if (in_quote) continue;
        if (byte == '%') return 100;
        if (byte == 0xe2 and index + 2 < text.len and
            text[index + 1] == 0x80 and text[index + 2] == 0xb0)
        {
            return 1000;
        }
    }
    return 1;
}

/// Round `value` at `digits` fraction digits with ties going to the even
/// digit, matching the HALF_EVEN mode ICU's DecimalFormat applies by default.
const pow10_float = [_]f64{
    1, 10, 100, 1000, 10000, 100000, 1000000, 10000000, 100000000, 1000000000,
};
const pow10_int = [_]u64{
    1, 10, 100, 1000, 10000, 100000, 1000000, 10000000, 100000000, 1000000000,
};

/// Exact powers of ten up to 10^22, the largest exactly representable in
/// f64. Integer exponents outside this range fall back to `pow`.
const pow10_exact = [_]f64{
    1e0,  1e1,  1e2,  1e3,  1e4,  1e5,  1e6,  1e7,  1e8,  1e9,  1e10, 1e11,
    1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22,
};

fn pow10Signed(exponent: i32) f64 {
    if (exponent >= 0) {
        if (exponent < pow10_exact.len) {
            return pow10_exact[@intCast(exponent)];
        }
    } else if (-exponent < pow10_exact.len) {
        return 1.0 / pow10_exact[@intCast(-exponent)];
    }
    return std.math.pow(f64, 10.0, @floatFromInt(exponent));
}

/// floor(log10(value)) for finite positive values, using the binary
/// exponent as an estimate and correcting against the power table.
fn floorLog10(value: f64) i32 {
    const bits: u64 = @bitCast(value);
    const biased: u32 = @intCast((bits >> 52) & 0x7ff);
    if (biased == 0 or biased == 0x7ff) {
        return @intFromFloat(@floor(@log10(value)));
    }
    const binary_exponent = @as(i32, @intCast(biased)) - 1023;
    var exponent: i32 = @intFromFloat(@floor(
        @as(f64, @floatFromInt(binary_exponent)) * 0.3010299956639812,
    ));
    if (exponent < -21 or exponent > 21) {
        return @intFromFloat(@floor(@log10(value)));
    }
    if (pow10Signed(exponent) > value) exponent -= 1;
    if (pow10Signed(exponent + 1) <= value) exponent += 1;
    return exponent;
}

fn pow10(digits: u8) f64 {
    return if (digits < pow10_float.len)
        pow10_float[digits]
    else
        pow10Signed(@intCast(digits));
}

fn roundingNeeded(magnitude: f64, digits: u8) bool {
    const scaled = magnitude * pow10(digits);
    if (!std.math.isFinite(scaled)) return false;
    return scaled != @floor(scaled);
}

fn roundMagnitude(
    magnitude: f64,
    digits: u8,
    mode: RoundingMode,
    negative: bool,
) f64 {
    const scale = pow10(digits);
    const scaled = magnitude * scale;
    if (!std.math.isFinite(scaled)) return magnitude;
    const lower = @floor(scaled);
    const fraction = scaled - lower;
    var rounded = lower;
    switch (mode) {
        .half_even => {
            if (fraction > 0.5 or
                (fraction == 0.5 and @mod(lower, 2.0) != 0.0))
            {
                rounded = lower + 1.0;
            }
        },
        .half_up => {
            if (fraction >= 0.5) rounded = lower + 1.0;
        },
        .half_down => {
            if (fraction > 0.5) rounded = lower + 1.0;
        },
        .up => {
            if (fraction > 0) rounded = lower + 1.0;
        },
        .down => {},
        .ceiling => {
            if (!negative and fraction > 0) rounded = lower + 1.0;
        },
        .floor => {
            if (negative and fraction > 0) rounded = lower + 1.0;
        },
        .half_ceil => {
            if (fraction > 0.5 or (fraction == 0.5 and !negative)) {
                rounded = lower + 1.0;
            }
        },
        .half_floor => {
            if (fraction > 0.5 or (fraction == 0.5 and negative)) {
                rounded = lower + 1.0;
            }
        },
        .half_trunc => {
            if (fraction > 0.5) rounded = lower + 1.0;
        },
        .unnecessary => {},
    }
    return rounded / scale;
}

fn roundSigned(value: f64, digits: u8, mode: RoundingMode) f64 {
    const negative = value < 0;
    const rounded = roundMagnitude(@abs(value), digits, mode, negative);
    return if (negative) -rounded else rounded;
}

/// Two decimal digits per table entry, used by `formatUnsigned` to halve
/// the number of constant divisions.
const digit_pairs: [200]u8 = blk: {
    var table: [200]u8 = undefined;
    for (0..100) |value| {
        table[value * 2] = '0' + @as(u8, @intCast(value / 10));
        table[value * 2 + 1] = '0' + @as(u8, @intCast(value % 10));
    }
    break :blk table;
};

fn formatUnsigned(buffer: []u8, value: u64) usize {
    var temp: [20]u8 = undefined;
    var index: usize = temp.len;
    var remaining = value;
    while (remaining >= 100) {
        const pair: usize = @intCast((remaining % 100) * 2);
        remaining /= 100;
        index -= 2;
        temp[index] = digit_pairs[pair];
        temp[index + 1] = digit_pairs[pair + 1];
    }
    if (remaining >= 10) {
        const pair: usize = @intCast(remaining * 2);
        index -= 2;
        temp[index] = digit_pairs[pair];
        temp[index + 1] = digit_pairs[pair + 1];
    } else {
        index -= 1;
        temp[index] = '0' + @as(u8, @intCast(remaining));
    }
    const length = temp.len - index;
    @memcpy(buffer[0..length], temp[index..]);
    return length;
}

/// Write a pre-rounded non-negative value with exactly `digits` fraction
/// digits. Integer arithmetic avoids Zig's general float formatter, which is
/// several times slower for the small fixed precisions number patterns use.
fn formatFloat(buffer: []u8, value: f64, digits: u8) []const u8 {
    if (digits < pow10_float.len) {
        const scaled = value * pow10_float[digits];
        if (scaled < 9_007_199_254_740_992.0) {
            const total: u64 = @intFromFloat(@round(scaled));
            const scale: u64 = pow10_int[digits];
            const fraction = total % scale;
            var length = formatUnsigned(buffer, total / scale);
            if (digits > 0) {
                // Convert the fraction with the same constant-division
                // helper, then left-pad to the requested width. The old
                // loop divided by a runtime divisor on every digit.
                var fraction_buffer: [20]u8 = undefined;
                const fraction_length = formatUnsigned(
                    &fraction_buffer,
                    fraction,
                );
                buffer[length] = '.';
                length += 1;
                const pad = @as(usize, digits) - fraction_length;
                @memset(buffer[length..][0..pad], '0');
                length += pad;
                @memcpy(
                    buffer[length..][0..fraction_length],
                    fraction_buffer[0..fraction_length],
                );
                length += fraction_length;
            }
            return buffer[0..length];
        }
    }
    return switch (digits) {
        0 => std.fmt.bufPrint(buffer, "{d:.0}", .{value}) catch unreachable,
        1 => std.fmt.bufPrint(buffer, "{d:.1}", .{value}) catch unreachable,
        2 => std.fmt.bufPrint(buffer, "{d:.2}", .{value}) catch unreachable,
        3 => std.fmt.bufPrint(buffer, "{d:.3}", .{value}) catch unreachable,
        4 => std.fmt.bufPrint(buffer, "{d:.4}", .{value}) catch unreachable,
        5 => std.fmt.bufPrint(buffer, "{d:.5}", .{value}) catch unreachable,
        6 => std.fmt.bufPrint(buffer, "{d:.6}", .{value}) catch unreachable,
        7 => std.fmt.bufPrint(buffer, "{d:.7}", .{value}) catch unreachable,
        8 => std.fmt.bufPrint(buffer, "{d:.8}", .{value}) catch unreachable,
        else => std.fmt.bufPrint(buffer, "{d:.9}", .{value}) catch unreachable,
    };
}

fn appendGroupedDigits(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    digits: []const u8,
    pattern: Pattern,
    locale: *const data.Locale,
    plain_digits: bool,
    use_grouping: bool,
    grouping: GroupingMode,
    fields: ?*std.ArrayList(NumberFieldPosition),
) Error!void {
    const length = digits.len;
    var primary = @as(usize, pattern.group_primary);
    var secondary = @as(usize, pattern.group_secondary);
    if (grouping == .thousands) {
        primary = 3;
        secondary = 3;
    }
    // ICU's default number format groups as soon as the integer part exceeds
    // the primary grouping size; CLDR's minimumGroupingDigits is opt-in via
    // the API and is not applied by default.
    const enabled = use_grouping and switch (grouping) {
        .off => false,
        .auto, .on_aligned, .thousands => true,
        .min2 => length > primary + 1,
        .locale => length > primary + @as(usize, if (locale.min_grouping > 1)
            locale.min_grouping - 1
        else
            0),
    };
    if (!enabled or primary == 0 or length <= primary) {
        const start = output.items.len;
        if (plain_digits) {
            try appendShort(allocator, output, digits);
        } else {
            for (digits) |byte| {
                try appendDigit(allocator, output, byte - '0', locale);
            }
        }
        try recordField(allocator, fields, .integer, start, output.items.len);
        return;
    }

    // Build the group sizes from the right: the last group holds `primary`
    // digits and every preceding group holds `secondary` (or `primary` when
    // the pattern has a single group size, as in Indian "#,##,##0").
    var sizes: [32]usize = undefined;
    var count: usize = 0;
    var remaining = length;
    sizes[count] = @min(primary, remaining);
    count += 1;
    remaining -= sizes[0];
    const step = if (secondary > 0) secondary else primary;
    while (remaining > 0 and count < sizes.len) {
        const take = @min(step, remaining);
        sizes[count] = take;
        count += 1;
        remaining -= take;
    }
    if (remaining > 0) {
        // Extremely long digit strings fall back to one group.
        const start = output.items.len;
        if (plain_digits) {
            try appendShort(allocator, output, digits);
        } else {
            for (digits) |byte| {
                try appendDigit(allocator, output, byte - '0', locale);
            }
        }
        try recordField(allocator, fields, .integer, start, output.items.len);
        return;
    }

    var index: usize = 0;
    var group_index = count;
    while (group_index > 0) {
        group_index -= 1;
        if (index > 0) {
            const separator_start = output.items.len;
            try appendShort(allocator, output, locale.group);
            try recordField(
                allocator,
                fields,
                .grouping_separator,
                separator_start,
                output.items.len,
            );
        }
        const group_start = output.items.len;
        const end = index + sizes[group_index];
        if (plain_digits) {
            try appendShort(allocator, output, digits[index..end]);
        } else {
            for (digits[index..end]) |byte| {
                try appendDigit(allocator, output, byte - '0', locale);
            }
        }
        try recordField(
            allocator,
            fields,
            .integer,
            group_start,
            output.items.len,
        );
        index = end;
    }
}

/// True when the locale's digits are ASCII `0`..`9`, so a digit slice can be
/// appended verbatim.
fn hasAsciiDigits(locale: *const data.Locale) bool {
    for (locale.digits, 0..) |codepoint, index| {
        if (codepoint != '0' + index) return false;
    }
    return true;
}

fn appendDigit(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    digit: u8,
    locale: *const data.Locale,
) Error!void {
    const codepoint = locale.digits[@as(usize, digit)];
    var buffer: [4]u8 = undefined;
    const length = std.unicode.utf8Encode(codepoint, &buffer) catch
        unreachable;
    try appendShort(allocator, output, buffer[0..length]);
}

fn needsCurrencySpaceAfterNumber(text: []const u8) bool {
    const codepoint = lastCodepoint(text) orelse return false;
    return properties.category(codepoint) == .Nd;
}

fn needsCurrencySpaceBeforeSymbol(symbol: []const u8) bool {
    const codepoint = lastCodepoint(symbol) orelse return false;
    const category = properties.category(codepoint);
    return category != .Sc and category != .Zs and category != .Zl and
        category != .Zp;
}

fn affixHasContentAfter(affix: []const u8, start: usize) bool {
    var index = start;
    var in_quote = false;
    while (index < affix.len) : (index += 1) {
        const byte = affix[index];
        if (byte == '\'') {
            in_quote = !in_quote;
            continue;
        }
        if (!in_quote and byte != ' ') return true;
    }
    return false;
}

fn appendAffix(
    allocator: std.mem.Allocator,
    output: *std.ArrayList(u8),
    affix: []const u8,
    locale: *const data.Locale,
    currency_display: []const u8,
    percent_symbol: []const u8,
    fields: ?*std.ArrayList(NumberFieldPosition),
    prefix: bool,
    auto_currency_spacing: bool,
    number_starts_with_digit: bool,
) Error!void {
    var in_quote = false;
    var index: usize = 0;
    while (index < affix.len) : (index += 1) {
        const byte = affix[index];
        if (byte == '\'') {
            if (index + 1 < affix.len and affix[index + 1] == '\'') {
                try output.append(allocator, '\'');
                index += 1;
            } else {
                in_quote = !in_quote;
            }
            continue;
        }
        if (!in_quote and byte == 0xc2 and index + 1 < affix.len and
            affix[index + 1] == 0xa4)
        {
            if (auto_currency_spacing and !prefix and
                needsCurrencySpaceAfterNumber(output.items) and
                needsCurrencySpaceBeforeSymbol(currency_display))
            {
                try appendShort(allocator, output, "\u{00a0}");
            }
            const start = output.items.len;
            try appendShort(allocator, output, currency_display);
            try recordField(
                allocator,
                fields,
                .currency,
                start,
                output.items.len,
            );
            var next_index = index + 2;
            if (next_index + 1 < affix.len and affix[next_index] == 0xc2 and
                affix[next_index + 1] == 0xa4)
            {
                next_index += 2;
            }
            if (auto_currency_spacing and prefix and
                number_starts_with_digit and
                !affixHasContentAfter(affix, next_index) and
                needsCurrencySpaceBeforeSymbol(currency_display))
            {
                try appendShort(allocator, output, "\u{00a0}");
            }
            index = next_index - 1;
            continue;
        }
        // ICU substitutes the localized symbols for pattern characters in
        // affixes; the localized minus sign carries RTL bidi marks.
        if (!in_quote and byte == '-') {
            const start = output.items.len;
            try appendShort(allocator, output, locale.minus);
            try recordField(allocator, fields, .sign, start, output.items.len);
            continue;
        }
        if (!in_quote and byte == '%') {
            const start = output.items.len;
            try appendShort(allocator, output, percent_symbol);
            try recordField(
                allocator,
                fields,
                .percent,
                start,
                output.items.len,
            );
            continue;
        }
        try output.append(allocator, byte);
    }
}

const CurrencySymbol = struct {
    code: []const u8,
    symbol: []const u8,
};

const currency_symbols = [_]CurrencySymbol{
    .{ .code = "USD", .symbol = "$" },
    .{ .code = "EUR", .symbol = "\u{20ac}" },
    .{ .code = "GBP", .symbol = "\u{00a3}" },
    .{ .code = "JPY", .symbol = "\u{00a5}" },
    .{ .code = "CNY", .symbol = "CN\u{00a5}" },
    .{ .code = "KRW", .symbol = "\u{20a9}" },
    .{ .code = "INR", .symbol = "\u{20b9}" },
    .{ .code = "RUB", .symbol = "\u{20bd}" },
    .{ .code = "BRL", .symbol = "R$" },
    .{ .code = "CAD", .symbol = "CA$" },
    .{ .code = "AUD", .symbol = "A$" },
    .{ .code = "CHF", .symbol = "CHF" },
    .{ .code = "SEK", .symbol = "kr" },
    .{ .code = "NOK", .symbol = "kr" },
    .{ .code = "DKK", .symbol = "kr" },
    .{ .code = "PLN", .symbol = "z\u{0142}" },
    .{ .code = "TRY", .symbol = "\u{20ba}" },
    .{ .code = "ILS", .symbol = "\u{20aa}" },
    .{ .code = "AED", .symbol = "AED" },
    .{ .code = "SAR", .symbol = "SAR" },
    .{ .code = "HKD", .symbol = "HK$" },
    .{ .code = "SGD", .symbol = "S$" },
    .{ .code = "NZD", .symbol = "NZ$" },
    .{ .code = "ZAR", .symbol = "R" },
    .{ .code = "MXN", .symbol = "MX$" },
};

fn currencySymbol(code: []const u8) []const u8 {
    for (currency_symbols) |entry| {
        if (std.mem.eql(u8, entry.code, code)) return entry.symbol;
    }
    return code;
}

const locale_cache_len = 8;
const locale_cache_name_len = 24;

const LocaleCacheEntry = struct {
    name: [locale_cache_name_len]u8 = [_]u8{0} ** locale_cache_name_len,
    name_len: u8 = 0,
    found: bool = false,
    result: *const data.Locale = undefined,
};

/// Repeated formatting with one locale should not repeat the binary search
/// over the locale table.
threadlocal var locale_cache: [locale_cache_len]LocaleCacheEntry =
    [_]LocaleCacheEntry{.{}} ** locale_cache_len;

fn findLocale(locale: []const u8) ?*const data.Locale {
    var hash: usize = locale.len;
    for (locale) |byte| hash = hash *% 31 +% byte;
    if (locale.len <= locale_cache_name_len) {
        const slot = &locale_cache[hash & (locale_cache_len - 1)];
        if (slot.name_len == locale.len and
            std.mem.eql(u8, slot.name[0..slot.name_len], locale))
        {
            return if (slot.found) slot.result else null;
        }
        const result = findLocaleUncached(locale);
        slot.name_len = @intCast(locale.len);
        @memcpy(slot.name[0..locale.len], locale);
        slot.found = result != null;
        if (result) |value| slot.result = value;
        return result;
    }
    return findLocaleUncached(locale);
}

fn findLocaleUncached(locale: []const u8) ?*const data.Locale {
    if (lookup(locale)) |result| return result;

    var buffer: [64]u8 = undefined;
    var len: usize = 0;
    for (locale) |byte| {
        if (len == buffer.len) break;
        buffer[len] = if (byte == '-') '_' else byte;
        len += 1;
    }
    if (lookup(buffer[0..len])) |result| return result;
    if (std.mem.indexOfAny(u8, locale, "-_")) |position| {
        if (lookup(locale[0..position])) |result| return result;
    }
    return null;
}

fn lookup(locale: []const u8) ?*const data.Locale {
    var low: usize = 0;
    var high = data.locales.len;
    while (low < high) {
        const mid = low + (high - low) / 2;
        const entry = data.locales[mid];
        switch (std.mem.order(u8, entry.id, locale)) {
            .lt => low = mid + 1,
            .gt => high = mid,
            .eq => return &data.locales[mid],
        }
    }
    return null;
}

pub const ParseOptions = struct {
    style: Style = .decimal,
    currency: ?[]const u8 = null,
    numbering_system: ?[]const u8 = null,
    permille: bool = false,
    /// Accept grouping separators in any position and ASCII digits
    /// alongside the locale's digits, matching ICU's lenient parsing.
    lenient: bool = true,
};

const ParseCursor = struct {
    text: []const u8,
    index: usize = 0,

    fn peek(self: *const ParseCursor) ?u21 {
        if (self.index >= self.text.len) return null;
        const byte = self.text[self.index];
        // Numbers are overwhelmingly ASCII; skip the UTF-8 decoder there.
        if (byte < 0x80) return byte;
        const length = std.unicode.utf8ByteSequenceLength(byte) catch
            return null;
        if (self.index + length > self.text.len) return null;
        return std.unicode.utf8Decode(self.text[self.index..][0..length]) catch
            null;
    }

    fn skipSpace(self: *ParseCursor) void {
        while (self.peek()) |codepoint| {
            if (!isParseSpace(codepoint)) return;
            self.index += utf8LengthAt(self.text, self.index);
        }
    }

    fn match(self: *ParseCursor, symbol: []const u8) bool {
        if (symbol.len == 0) return false;
        if (!std.mem.startsWith(u8, self.text[self.index..], symbol)) {
            return false;
        }
        self.index += symbol.len;
        return true;
    }

    fn matchAny(self: *ParseCursor, symbols: []const []const u8) bool {
        for (symbols) |symbol| {
            if (self.match(symbol)) return true;
        }
        return false;
    }
};

fn isParseSpace(codepoint: u21) bool {
    return codepoint == ' ' or codepoint == '\t' or codepoint == '\n' or
        codepoint == '\r' or codepoint == 0x00A0 or codepoint == 0x2007 or
        codepoint == 0x2009 or codepoint == 0x202F or codepoint == 0x3000;
}

fn utf8LengthAt(text: []const u8, index: usize) usize {
    if (text[index] < 0x80) return 1;
    return std.unicode.utf8ByteSequenceLength(text[index]) catch 1;
}

/// Exact powers of ten used by the fast decimal conversion.
const pow10_table = [_]f64{
    1e0, 1e1, 1e2,  1e3,  1e4,  1e5,  1e6,  1e7,
    1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15,
};

fn parseDigit(locale: *const data.Locale, codepoint: u21) ?u8 {
    if (codepoint >= '0' and codepoint <= '9') {
        return @intCast(codepoint - '0');
    }
    for (locale.digits, 0..) |digit, index| {
        if (digit == codepoint) return @intCast(index);
    }
    return null;
}

pub const ParseResult = struct {
    value: f64,
    /// Byte offset just past the parsed number, matching ICU's `pos`.
    end: usize,
};

/// Parse a localized decimal number prefix, returning the value and the
/// offset where parsing stopped. ICU's `unum_parseDouble` contract.
pub fn parseFloatPrefix(
    text: []const u8,
    locale_name: []const u8,
    options: ParseOptions,
) ?ParseResult {
    var locale_storage: data.Locale = undefined;
    const format_options = Options{
        .numbering_system = options.numbering_system,
    };
    const locale = resolveLocale(locale_name, &format_options, &locale_storage);

    var cursor = ParseCursor{ .text = text };
    cursor.skipSpace();
    const start = cursor.index;

    if (cursor.match(locale.nan)) {
        return .{ .value = std.math.nan(f64), .end = cursor.index };
    }
    if (cursor.match(locale.infinity)) {
        return .{ .value = std.math.inf(f64), .end = cursor.index };
    }
    cursor.index = start;

    var negative = false;
    var parenthesized = false;
    if (options.style == .currency and cursor.peek() == '(') {
        parenthesized = true;
        cursor.index += 1;
        cursor.skipSpace();
    }
    if (cursor.matchAny(&.{ locale.minus, "-", "\xe2\x88\x92" })) {
        negative = true;
    } else {
        _ = cursor.matchAny(&.{ locale.plus, "+" });
    }
    cursor.skipSpace();

    var scale: f64 = 1.0;
    if (options.style == .percent) {
        if (cursor.matchAny(&.{ locale.percent, "%" })) scale = 0.01;
    } else if (options.permille) {
        if (cursor.matchAny(&.{ "\xe2\x80\xb0", locale.percent })) scale = 0.001;
    } else if (options.style == .currency) {
        if (options.currency) |code| {
            const symbol = currencyDisplayText(locale, code, .symbol);
            _ = cursor.matchAny(&.{ symbol, code });
            cursor.skipSpace();
        }
    }

    var ascii: [128]u8 = undefined;
    var length: usize = 0;
    var seen_digit = false;
    var seen_decimal = false;
    var last_was_digit = false;

    // Most locales use a one-byte ASCII decimal and grouping symbol, and
    // most input is ASCII. Recognizing those inline avoids three symbol
    // probes per character in the hot loop.
    const decimal_ascii: ?u8 = if (locale.decimal.len == 1 and
        locale.decimal[0] < 0x80) locale.decimal[0] else null;
    const group_ascii: ?u8 = if (locale.group.len == 1 and
        locale.group[0] < 0x80) locale.group[0] else null;

    // Simple numbers (at most 15 digits, no exponent) are converted from an
    // exact integer mantissa instead of the generic float parser.
    const max_fast_digits = 15;
    var mantissa: u64 = 0;
    var digit_count: usize = 0;
    var fraction_digits: usize = 0;
    var fast_ok = true;

    while (cursor.index < text.len) {
        const byte = text[cursor.index];
        if (byte < 0x80) {
            if (decimal_ascii) |symbol| {
                if (byte == symbol) {
                    if (seen_decimal) break;
                    if (length + 1 >= ascii.len) return null;
                    seen_decimal = true;
                    last_was_digit = false;
                    ascii[length] = '.';
                    length += 1;
                    cursor.index += 1;
                    continue;
                }
            }
            if (group_ascii) |symbol| {
                if (byte == symbol) {
                    if (!options.lenient and
                        (!seen_digit or seen_decimal or !last_was_digit))
                    {
                        return null;
                    }
                    last_was_digit = false;
                    cursor.index += 1;
                    continue;
                }
            }
            if (byte >= '0' and byte <= '9') {
                if (length + 1 >= ascii.len) return null;
                ascii[length] = byte;
                length += 1;
                seen_digit = true;
                last_was_digit = true;
                if (digit_count < max_fast_digits) {
                    mantissa = mantissa * 10 + (byte - '0');
                    digit_count += 1;
                    if (seen_decimal) fraction_digits += 1;
                } else {
                    fast_ok = false;
                }
                cursor.index += 1;
                continue;
            }
        }
        const save = cursor.index;
        if (cursor.match(locale.decimal)) {
            if (seen_decimal) {
                cursor.index = save;
                break;
            }
            if (length + 1 >= ascii.len) return null;
            seen_decimal = true;
            last_was_digit = false;
            ascii[length] = '.';
            length += 1;
            continue;
        }
        cursor.index = save;
        if (cursor.match(locale.group)) {
            if (!options.lenient and
                (!seen_digit or seen_decimal or !last_was_digit))
            {
                return null;
            }
            last_was_digit = false;
            continue;
        }
        cursor.index = save;
        const codepoint = cursor.peek() orelse return null;
        const digit = parseDigit(locale, codepoint) orelse break;
        if (length + 1 >= ascii.len) return null;
        ascii[length] = '0' + digit;
        length += 1;
        seen_digit = true;
        last_was_digit = true;
        if (digit_count < max_fast_digits) {
            mantissa = mantissa * 10 + digit;
            digit_count += 1;
            if (seen_decimal) fraction_digits += 1;
        } else {
            fast_ok = false;
        }
        cursor.index += utf8LengthAt(text, cursor.index);
    }
    if (!seen_digit) return null;

    const exponent_start = cursor.index;
    const before_exponent = length;
    if (cursor.matchAny(&.{ locale.exponential, "e", "E" })) {
        fast_ok = false;
        if (length + 4 >= ascii.len) return null;
        ascii[length] = 'e';
        length += 1;
        if (cursor.matchAny(&.{ locale.minus, "-", "\xe2\x88\x92" })) {
            ascii[length] = '-';
            length += 1;
        } else if (cursor.matchAny(&.{ locale.plus, "+" })) {
            ascii[length] = '+';
            length += 1;
        }
        var exponent_digits = false;
        while (cursor.index < text.len) {
            const codepoint = cursor.peek() orelse return null;
            const digit = parseDigit(locale, codepoint) orelse break;
            if (length + 1 >= ascii.len) return null;
            ascii[length] = '0' + digit;
            length += 1;
            exponent_digits = true;
            cursor.index += utf8LengthAt(text, cursor.index);
        }
        if (!exponent_digits) {
            cursor.index = exponent_start;
            length = before_exponent;
        }
    }

    const before_suffix_space = cursor.index;
    cursor.skipSpace();
    var suffix_matched = false;
    if (options.style == .percent) {
        if (cursor.matchAny(&.{ locale.percent, "%" })) {
            scale = 0.01;
            suffix_matched = true;
        }
    } else if (options.permille) {
        if (cursor.matchAny(&.{ "\xe2\x80\xb0", locale.percent })) {
            scale = 0.001;
            suffix_matched = true;
        }
    } else if (options.style == .currency) {
        if (options.currency) |code| {
            const symbol = currencyDisplayText(locale, code, .symbol);
            if (cursor.matchAny(&.{ symbol, code })) suffix_matched = true;
        }
    }
    if (!suffix_matched) cursor.index = before_suffix_space;
    if (parenthesized) {
        cursor.skipSpace();
        if (cursor.peek() != ')') return null;
        cursor.index += 1;
        negative = true;
    }

    const magnitude = if (fast_ok)
        @as(f64, @floatFromInt(mantissa)) / pow10_table[fraction_digits]
    else
        std.fmt.parseFloat(f64, ascii[0..length]) catch return null;
    const value = if (negative) -magnitude else magnitude;
    return .{ .value = value * scale, .end = cursor.index };
}

/// Parse a localized decimal number that must span the whole string apart
/// from surrounding whitespace.
pub fn parseFloat(
    text: []const u8,
    locale_name: []const u8,
    options: ParseOptions,
) ?f64 {
    const result = parseFloatPrefix(text, locale_name, options) orelse
        return null;
    var end = result.end;
    while (end < text.len) {
        const length = utf8LengthAt(text, end);
        const codepoint = std.unicode.utf8Decode(text[end..][0..length]) catch
            return null;
        if (!isParseSpace(codepoint)) return null;
        end += length;
    }
    return result.value;
}

/// Parse a localized integer, truncating any fraction toward zero.
pub fn parseInt(
    text: []const u8,
    locale_name: []const u8,
    options: ParseOptions,
) ?i64 {
    const value = parseFloat(text, locale_name, options) orelse return null;
    if (!std.math.isFinite(value)) return null;
    const truncated = @trunc(value);
    if (truncated < -9223372036854775808.0 or
        truncated >= 9223372036854775808.0)
    {
        return null;
    }
    return @intFromFloat(truncated);
}

/// Default CLDR numbering system for a locale (region-aware).
pub fn defaultNumberingSystem(locale_name: []const u8) []const u8 {
    const split = misc.splitNumberingSystem(locale_name);
    if (split.system) |system| {
        if (numbering_systems.find(system) != null) return system;
    }
    const base = findLocale(split.locale) orelse findLocale("en").?;
    return base.numbering_system;
}

/// True when a CLDR numbering system identifier is available.
pub fn numberingSystemSupported(name: []const u8) bool {
    return numbering_systems.find(name) != null;
}

/// Plural category for a value formatted with `options` (matching the
/// rounding and visible fraction digits used by the formatter).
pub fn pluralCategoryForValue(
    locale_name: []const u8,
    value: f64,
    options: Options,
) plural.Category {
    if (!std.math.isFinite(value)) return .other;
    if (options.style == .compact) {
        return misc.pluralCategory(locale_name, value);
    }
    var locale_storage: data.Locale = undefined;
    const locale = resolveLocale(locale_name, &options, &locale_storage);
    const pattern_text = switch (options.style) {
        .decimal => locale.decimal_pattern,
        .percent => locale.percent_pattern,
        .currency => blk: {
            const code = options.currency orelse break :blk locale.decimal_pattern;
            const display_text = currencyDisplayText(
                locale,
                code,
                options.currency_display,
            );
            break :blk currencyPatternText(locale, &options, display_text);
        },
        .scientific => locale.decimal_pattern,
        .compact => unreachable,
    };
    const pattern = parsePatternCached(pattern_text) orelse return .other;
    var min_fraction = options.min_fraction_digits orelse pattern.fraction_min;
    var max_fraction = options.max_fraction_digits orelse pattern.fraction_max;
    if (options.skeleton) {
        if (options.min_fraction_digits == null) min_fraction = 0;
        if (options.max_fraction_digits == null) max_fraction = 6;
    }
    if (options.style == .currency) {
        const code = options.currency orelse return .other;
        const digits = currencyDigits(code);
        if (options.min_fraction_digits == null) min_fraction = digits;
        if (options.max_fraction_digits == null) max_fraction = digits;
    }
    if (min_fraction > max_fraction) max_fraction = min_fraction;
    if (max_fraction > 9) max_fraction = 9;
    if (min_fraction > max_fraction) min_fraction = max_fraction;
    const magnitude = @abs(value) *
        @as(f64, @floatFromInt(pattern.multiplier));
    return compactCategory(
        locale_name,
        magnitude,
        max_fraction,
        min_fraction,
        0,
        options.rounding_mode,
    );
}

/// Plural category for an integer decimal digit string with visible
/// fractional zeros (used by BigInt formatting).
pub fn pluralCategoryForDigits(
    locale_name: []const u8,
    digits: []const u8,
    fraction_digits: u8,
) plural.Category {
    var value: u64 = 0;
    for (digits) |byte| {
        if (byte < '0' or byte > '9') continue;
        value = value *% 10 +% (byte - '0');
    }
    return plural.category(locale_name, .{
        .n = @floatFromInt(value),
        .i = value,
        .v = fraction_digits,
        .w = fraction_digits,
        .f = 0,
        .t = 0,
        .e = 0,
    });
}

/// Convert ASCII digits in `ascii` to a locale's numbering system while
/// leaving other bytes untouched.
pub fn formatAsciiDigitsAlloc(
    allocator: std.mem.Allocator,
    ascii: []const u8,
    locale_name: []const u8,
    numbering_system: ?[]const u8,
) Error![]u8 {
    var locale_storage: data.Locale = undefined;
    const options = Options{ .numbering_system = numbering_system };
    const locale = resolveLocale(locale_name, &options, &locale_storage);
    var out = std.ArrayList(u8).empty;
    errdefer out.deinit(allocator);
    for (ascii) |byte| {
        if (byte >= '0' and byte <= '9') {
            var buffer: [4]u8 = undefined;
            const length = std.unicode.utf8Encode(
                locale.digits[byte - '0'],
                &buffer,
            ) catch return error.InvalidPattern;
            try appendShort(allocator, &out, buffer[0..length]);
        } else {
            try out.append(allocator, byte);
        }
    }
    return out.toOwnedSlice(allocator);
}

fn stripLeadingZeros(digits: []const u8) []const u8 {
    var index: usize = 0;
    while (index + 1 < digits.len and digits[index] == '0') : (index += 1) {}
    return digits[index..];
}

/// Format an arbitrary-precision integer (ASCII decimal digits, unsigned)
/// using CLDR patterns, grouping, digits, and currency/percent affixes.
pub fn formatDigitsAlloc(
    allocator: std.mem.Allocator,
    digits: []const u8,
    negative: bool,
    locale_name: []const u8,
    options: Options,
) Error![]u8 {
    return formatDigitsFieldsAlloc(
        allocator,
        digits,
        negative,
        locale_name,
        options,
        null,
    );
}

/// Like `formatDigitsAlloc`, recording formatted field byte ranges.
pub fn formatDigitsFieldsAlloc(
    allocator: std.mem.Allocator,
    digits: []const u8,
    negative_input: bool,
    locale_name: []const u8,
    options: Options,
    fields: ?*std.ArrayList(NumberFieldPosition),
) Error![]u8 {
    if (fields) |list| list.clearRetainingCapacity();
    if (options.style == .compact or options.style == .scientific) {
        return error.InvalidPattern;
    }
    const clean = stripLeadingZeros(digits);
    var locale_storage: data.Locale = undefined;
    const locale = resolveLocale(locale_name, &options, &locale_storage);

    if (options.style == .currency and options.currency_display == .name) {
        const code = options.currency orelse return error.MissingCurrency;
        const fraction_digits = options.max_fraction_digits orelse
            currencyDigits(code);
        const min_fraction = options.min_fraction_digits orelse fraction_digits;
        const category = pluralCategoryForDigits(
            locale_name,
            clean,
            min_fraction,
        );
        const negative = switch (options.sign) {
            .never => false,
            else => negative_input,
        };
        const show_plus = !negative and switch (options.sign) {
            .always, .accounting_always => true,
            .except_zero => !(clean.len == 1 and clean[0] == '0'),
            else => false,
        };
        var output = std.ArrayList(u8).empty;
        errdefer output.deinit(allocator);
        if (negative) {
            const start = output.items.len;
            try appendShort(allocator, &output, locale.minus);
            try recordField(allocator, fields, .sign, start, output.items.len);
        } else if (show_plus) {
            const start = output.items.len;
            try appendShort(allocator, &output, locale.plus);
            try recordField(allocator, fields, .sign, start, output.items.len);
        }
        var name: []const u8 = code;
        if (currencyEntry(locale, code)) |entry| {
            name = entry.names[@intFromEnum(category)];
            if (name.len == 0) {
                name = entry.names[@intFromEnum(plural.Category.other)];
            }
            if (name.len == 0) name = code;
        }
        var unit_pattern = locale.currency_unit_patterns[@intFromEnum(category)];
        if (unit_pattern.len == 0) {
            unit_pattern = locale.currency_unit_patterns[
                @intFromEnum(plural.Category.other)
            ];
        }
        if (unit_pattern.len == 0) unit_pattern = "{0} {1}";
        const zeros = try allocator.alloc(u8, min_fraction);
        defer allocator.free(zeros);
        @memset(zeros, '0');
        const decimal_pattern = parsePatternCached(locale.decimal_pattern) orelse
            return error.InvalidPattern;
        var index: usize = 0;
        while (index < unit_pattern.len) {
            if (unit_pattern[index] == '{' and index + 2 < unit_pattern.len and
                unit_pattern[index + 2] == '}')
            {
                switch (unit_pattern[index + 1]) {
                    '0' => {
                        var inner_fields: std.ArrayList(NumberFieldPosition) = .empty;
                        defer inner_fields.deinit(allocator);
                        try formatPartsInto(
                            allocator,
                            clean,
                            zeros,
                            min_fraction,
                            false,
                            false,
                            decimal_pattern,
                            locale,
                            "",
                            options.use_grouping,
                            options.grouping,
                            options.integer_min_digits,
                            options.integer_max_digits,
                            locale.percent,
                            if (fields != null) &inner_fields else null,
                            &output,
                        );
                        if (fields) |list| {
                            try list.appendSlice(allocator, inner_fields.items);
                        }
                        index += 3;
                        continue;
                    },
                    '1' => {
                        const name_start = output.items.len;
                        try appendShort(allocator, &output, name);
                        try recordField(
                            allocator,
                            fields,
                            .currency,
                            name_start,
                            output.items.len,
                        );
                        index += 3;
                        continue;
                    },
                    else => {},
                }
            }
            try output.append(allocator, unit_pattern[index]);
            index += 1;
        }
        return output.toOwnedSlice(allocator);
    }

    var display_text: []const u8 = "";
    var pattern_text: []const u8 = "";
    if (options.style == .currency) {
        const code = options.currency orelse return error.MissingCurrency;
        display_text = currencyDisplayText(
            locale,
            code,
            options.currency_display,
        );
        pattern_text = currencyPatternText(locale, &options, display_text);
    } else if (options.style == .percent) {
        pattern_text = locale.percent_pattern;
    } else {
        pattern_text = locale.decimal_pattern;
    }
    var pattern = parsePatternCached(pattern_text) orelse
        return error.InvalidPattern;
    if (options.style == .percent and !options.percent_scale) {
        pattern.multiplier = 1;
    }
    var min_fraction = options.min_fraction_digits orelse pattern.fraction_min;
    var max_fraction = options.max_fraction_digits orelse pattern.fraction_max;
    if (options.skeleton) {
        if (options.min_fraction_digits == null) min_fraction = 0;
        if (options.max_fraction_digits == null) max_fraction = 6;
    }
    if (options.style == .currency) {
        const code = options.currency orelse return error.MissingCurrency;
        const digits_count = currencyDigits(code);
        if (options.min_fraction_digits == null) min_fraction = digits_count;
        if (options.max_fraction_digits == null) max_fraction = digits_count;
    }
    if (min_fraction > max_fraction) max_fraction = min_fraction;
    if (max_fraction > 9) max_fraction = 9;
    if (min_fraction > max_fraction) min_fraction = max_fraction;

    var scaled_digits = clean;
    var owned_scaled: ?[]u8 = null;
    defer if (owned_scaled) |owned| allocator.free(owned);
    if (options.style == .percent and pattern.multiplier == 100) {
        const scaled = try allocator.alloc(u8, clean.len + 2);
        @memcpy(scaled[0..clean.len], clean);
        scaled[clean.len] = '0';
        scaled[clean.len + 1] = '0';
        scaled_digits = scaled;
        owned_scaled = scaled;
    }
    if (options.strip_if_integer) {
        min_fraction = 0;
        max_fraction = 0;
    }
    const zeros = try allocator.alloc(u8, min_fraction);
    defer allocator.free(zeros);
    @memset(zeros, '0');

    const negative = switch (options.sign) {
        .never => false,
        else => negative_input,
    };
    const show_plus = !negative and switch (options.sign) {
        .always, .accounting_always => true,
        .except_zero => !(scaled_digits.len == 1 and scaled_digits[0] == '0'),
        else => false,
    };
    var output = std.ArrayList(u8).empty;
    errdefer output.deinit(allocator);
    try formatPartsInto(
        allocator,
        scaled_digits,
        zeros,
        min_fraction,
        negative,
        show_plus,
        pattern,
        locale,
        display_text,
        options.use_grouping,
        options.grouping,
        options.integer_min_digits,
        options.integer_max_digits,
        if (options.permille) "\u{2030}" else locale.percent,
        fields,
        &output,
    );
    return output.toOwnedSlice(allocator);
}


test "localized number parsing" {
    const testing = @import("std").testing;

    try testing.expectEqual(@as(?f64, 1234.5), parseFloat("1,234.5", "en", .{}));
    try testing.expectEqual(@as(?f64, 1234.5), parseFloat("1.234,5", "de", .{}));
    try testing.expectEqual(@as(?f64, 1234.5), parseFloat("1\u{00a0}234,5", "sv", .{}));
    try testing.expectEqual(@as(?f64, -42), parseFloat("-42", "en", .{}));
    try testing.expectEqual(@as(?f64, 0.5), parseFloat(".5", "en", .{}));
    try testing.expectEqual(@as(?f64, 1500), parseFloat("1.5E3", "en", .{}));
    try testing.expectEqual(
        @as(?f64, -3.5),
        parseFloat(
            "($3.50)",
            "en",
            .{ .style = .currency, .currency = "USD" },
        ),
    );
    try testing.expectApproxEqAbs(
        @as(f64, 0.12),
        parseFloat("12%", "en", .{ .style = .percent }).?,
        1e-12,
    );
    try testing.expectEqual(
        @as(?f64, 123),
        parseFloat(
            "\u{0661}\u{0662}\u{0663}",
            "ar",
            .{ .numbering_system = "arab" },
        ),
    );
    try testing.expectEqual(
        @as(?f64, 12.5),
        parseFloat(
            "$12.50",
            "en",
            .{ .style = .currency, .currency = "USD" },
        ),
    );

    try testing.expect(parseFloat("abc", "en", .{}) == null);
    try testing.expect(parseFloat("1.2.3", "en", .{}) == null);
    try testing.expect(parseFloat("12abc", "en", .{}) == null);
    try testing.expect(parseFloat("(3.5)", "en", .{}) == null);
    try testing.expect(parseFloat("", "en", .{}) == null);

    const prefix = parseFloatPrefix("12abc", "en", .{}).?;
    try testing.expectEqual(@as(f64, 12), prefix.value);
    try testing.expectEqual(@as(usize, 2), prefix.end);
    const dotted = parseFloatPrefix("1.2.3", "en", .{}).?;
    try testing.expectEqual(@as(f64, 1.2), dotted.value);
    try testing.expectEqual(@as(usize, 3), dotted.end);
    const spaced = parseFloatPrefix(" 42 ", "en", .{}).?;
    try testing.expectEqual(@as(f64, 42), spaced.value);
    try testing.expectEqual(@as(usize, 3), spaced.end);

    try testing.expectEqual(@as(?i64, 1234), parseInt("1,234", "en", .{}));
    try testing.expectEqual(@as(?i64, -7), parseInt("-7.9", "en", .{}));
    try testing.expectEqual(
        @as(?i64, 0),
        parseInt("12.5%", "en", .{ .style = .percent }),
    );
    try testing.expect(parseInt("inf", "en", .{}) == null);
}

test "number parsing conformance" {
    const testing = @import("std").testing;
    const fixture = @embedFile("parse_conformance.bin");
    try testing.expect(fixture.len >= 12);
    try testing.expectEqualStrings("CJXN", fixture[0..4]);
    const case_count = std.mem.readInt(u32, fixture[8..12], .little);
    var cursor: usize = 12;
    var failures: usize = 0;
    var index: usize = 0;
    while (index < case_count) : (index += 1) {
        const expected = @as(
            f64,
            @bitCast(std.mem.readInt(u64, fixture[cursor..][0..8], .little)),
        );
        const style = fixture[cursor + 8];
        const locale_len = fixture[cursor + 9];
        const text_len = std.mem.readInt(
            u16,
            fixture[cursor + 10 ..][0..2],
            .little,
        );
        cursor += 12;
        const locale = fixture[cursor..][0..locale_len];
        cursor += locale_len;
        const text = fixture[cursor..][0..text_len];
        cursor += text_len;

        const parsed = parseFloat(text, locale, .{
            .style = if (style == 3) .percent else .decimal,
        });
        if (parsed) |value| {
            const tolerance = @max(@abs(expected) * 1e-9, 1e-12);
            if (@abs(value - expected) > tolerance) {
                failures += 1;
                if (failures <= 10) {
                    std.debug.print(
                        "parse mismatch {s} '{s}': got {d}, want {d}\n",
                        .{ locale, text, value, expected },
                    );
                }
            }
        } else {
            failures += 1;
            if (failures <= 10) {
                std.debug.print(
                    "parse failed {s} '{s}' (want {d})\n",
                    .{ locale, text, expected },
                );
            }
        }
    }
    try testing.expectEqual(fixture.len, cursor);
    try testing.expectEqual(@as(usize, 0), failures);
}

test "decimal number formatting" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const en = try formatAlloc(allocator, 1234.5, "en", .{});
    defer allocator.free(en);
    try testing.expectEqualStrings("1,234.5", en);

    const grouped = try formatAlloc(allocator, 1234567, "en", .{});
    defer allocator.free(grouped);
    try testing.expectEqualStrings("1,234,567", grouped);

    const de = try formatAlloc(allocator, 1234.5, "de", .{});
    defer allocator.free(de);
    try testing.expectEqualStrings("1.234,5", de);

    const fr = try formatAlloc(allocator, 1234.5, "fr", .{});
    defer allocator.free(fr);
    try testing.expectEqualStrings("1\u{202f}234,5", fr);

    const ru = try formatAlloc(allocator, 1234.5, "ru", .{});
    defer allocator.free(ru);
    try testing.expectEqualStrings("1\u{00a0}234,5", ru);

    const hi = try formatAlloc(allocator, 1234567, "hi", .{});
    defer allocator.free(hi);
    try testing.expectEqualStrings("12,34,567", hi);
}

test "percent and currency formatting" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const percent = try formatAlloc(allocator, 0.25, "en", .{
        .style = .percent,
    });
    defer allocator.free(percent);
    try testing.expectEqualStrings("25%", percent);

    const de_percent = try formatAlloc(allocator, 0.25, "de", .{
        .style = .percent,
    });
    defer allocator.free(de_percent);
    try testing.expectEqualStrings("25\u{00a0}%", de_percent);

    const currency = try formatAlloc(allocator, 1234.5, "en", .{
        .style = .currency,
        .currency = "USD",
    });
    defer allocator.free(currency);
    try testing.expectEqualStrings("$1,234.50", currency);

    const euro = try formatAlloc(allocator, 1234.5, "de", .{
        .style = .currency,
        .currency = "EUR",
    });
    defer allocator.free(euro);
    try testing.expectEqualStrings("1.234,50\u{00a0}\u{20ac}", euro);
}

test "number field positions" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    var fields = std.ArrayList(NumberFieldPosition).empty;
    defer fields.deinit(allocator);
    const text = try formatFieldsAlloc(allocator, 1234.5, "en", .{}, &fields);
    defer allocator.free(text);
    try testing.expectEqualStrings("1,234.5", text);
    const expected = [_]struct { field: NumberField, value: []const u8 }{
        .{ .field = .integer, .value = "1" },
        .{ .field = .grouping_separator, .value = "," },
        .{ .field = .integer, .value = "234" },
        .{ .field = .decimal_separator, .value = "." },
        .{ .field = .fraction, .value = "5" },
    };
    try testing.expectEqual(expected.len, fields.items.len);
    for (expected, fields.items) |item, position| {
        try testing.expectEqual(item.field, position.field);
        try testing.expectEqualStrings(
            item.value,
            text[position.start..position.end],
        );
    }

    var currency_fields = std.ArrayList(NumberFieldPosition).empty;
    defer currency_fields.deinit(allocator);
    const currency = try formatFieldsAlloc(
        allocator,
        -1234.5,
        "en",
        .{ .style = .currency, .currency = "USD" },
        &currency_fields,
    );
    defer allocator.free(currency);
    try testing.expectEqualStrings("-$1,234.50", currency);
    const currency_expected = [_]struct {
        field: NumberField,
        value: []const u8,
    }{
        .{ .field = .sign, .value = "-" },
        .{ .field = .currency, .value = "$" },
        .{ .field = .integer, .value = "1" },
        .{ .field = .grouping_separator, .value = "," },
        .{ .field = .integer, .value = "234" },
        .{ .field = .decimal_separator, .value = "." },
        .{ .field = .fraction, .value = "50" },
    };
    try testing.expectEqual(currency_expected.len, currency_fields.items.len);
    for (currency_expected, currency_fields.items) |item, position| {
        try testing.expectEqual(item.field, position.field);
        try testing.expectEqualStrings(
            item.value,
            currency[position.start..position.end],
        );
    }

    var percent_fields = std.ArrayList(NumberFieldPosition).empty;
    defer percent_fields.deinit(allocator);
    const percent = try formatFieldsAlloc(
        allocator,
        0.25,
        "en",
        .{ .style = .percent },
        &percent_fields,
    );
    defer allocator.free(percent);
    try testing.expectEqualStrings("25%", percent);
    try testing.expectEqual(@as(usize, 2), percent_fields.items.len);
    try testing.expectEqual(NumberField.integer, percent_fields.items[0].field);
    try testing.expectEqual(NumberField.percent, percent_fields.items[1].field);
    try testing.expectEqualStrings(
        "%",
        percent[percent_fields.items[1].start..percent_fields.items[1].end],
    );
}

test "skeleton field positions" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    var fields = std.ArrayList(NumberFieldPosition).empty;
    defer fields.deinit(allocator);
    const percent = try formatSkeletonFieldsAlloc(
        allocator,
        25,
        "en",
        "percent",
        &fields,
    );
    defer allocator.free(percent);
    try testing.expectEqualStrings("25%", percent);
    try testing.expectEqual(@as(usize, 2), fields.items.len);
    try testing.expectEqual(NumberField.integer, fields.items[0].field);
    try testing.expectEqualStrings(
        "25",
        percent[fields.items[0].start..fields.items[0].end],
    );
    try testing.expectEqual(NumberField.percent, fields.items[1].field);

    var unit_fields = std.ArrayList(NumberFieldPosition).empty;
    defer unit_fields.deinit(allocator);
    const unit = try formatSkeletonFieldsAlloc(
        allocator,
        5,
        "en",
        "measure-unit/length-meter",
        &unit_fields,
    );
    defer allocator.free(unit);
    try testing.expectEqualStrings("5 m", unit);
    try testing.expectEqual(@as(usize, 1), unit_fields.items.len);
    try testing.expectEqual(NumberField.integer, unit_fields.items[0].field);
    try testing.expectEqualStrings(
        "5",
        unit[unit_fields.items[0].start..unit_fields.items[0].end],
    );

    var compact_fields = std.ArrayList(NumberFieldPosition).empty;
    defer compact_fields.deinit(allocator);
    const compact = try formatSkeletonFieldsAlloc(
        allocator,
        1200,
        "en",
        "compact-short",
        &compact_fields,
    );
    defer allocator.free(compact);
    try testing.expectEqualStrings("1.2K", compact);
    try testing.expectEqual(@as(usize, 4), compact_fields.items.len);
    try testing.expectEqual(NumberField.integer, compact_fields.items[0].field);
    try testing.expectEqual(NumberField.compact, compact_fields.items[3].field);
}

test "scientific and compact formatting" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const scientific = try formatAlloc(allocator, 1234, "en", .{
        .style = .scientific,
    });
    defer allocator.free(scientific);
    try testing.expectEqualStrings("1.234E3", scientific);

    const small = try formatAlloc(allocator, 0.0012, "en", .{
        .style = .scientific,
    });
    defer allocator.free(small);
    try testing.expectEqualStrings("1.2E-3", small);

    const negative = try formatAlloc(allocator, -1234, "en", .{
        .style = .scientific,
    });
    defer allocator.free(negative);
    try testing.expectEqualStrings("-1.234E3", negative);

    const rounded = try formatAlloc(allocator, 9.9999999, "en", .{
        .style = .scientific,
    });
    defer allocator.free(rounded);
    try testing.expectEqualStrings("1E1", rounded);

    const compact = try formatAlloc(allocator, 1234, "en", .{
        .style = .compact,
    });
    defer allocator.free(compact);
    try testing.expectEqualStrings("1.2K", compact);

    const compact_12k = try formatAlloc(allocator, 12345, "en", .{
        .style = .compact,
    });
    defer allocator.free(compact_12k);
    try testing.expectEqualStrings("12K", compact_12k);

    const compact_123k = try formatAlloc(allocator, 123456, "en", .{
        .style = .compact,
    });
    defer allocator.free(compact_123k);
    try testing.expectEqualStrings("123K", compact_123k);

    const compact_m = try formatAlloc(allocator, 1234567, "en", .{
        .style = .compact,
    });
    defer allocator.free(compact_m);
    try testing.expectEqualStrings("1.2M", compact_m);

    const compact_long = try formatAlloc(allocator, 1234, "en", .{
        .style = .compact,
        .compact_style = .long,
    });
    defer allocator.free(compact_long);
    try testing.expectEqualStrings("1.2 thousand", compact_long);

    const small_plain = try formatAlloc(allocator, 999, "en", .{
        .style = .compact,
    });
    defer allocator.free(small_plain);
    try testing.expectEqualStrings("999", small_plain);

    const japanese_plain = try formatAlloc(allocator, 1234, "ja", .{
        .style = .compact,
    });
    defer allocator.free(japanese_plain);
    try testing.expectEqualStrings("1234", japanese_plain);

    const japanese_man = try formatAlloc(allocator, 12345, "ja", .{
        .style = .compact,
    });
    defer allocator.free(japanese_man);
    try testing.expectEqualStrings("1.2万", japanese_man);

    const french_mille = try formatAlloc(allocator, 1000, "fr", .{
        .style = .compact,
        .compact_style = .long,
    });
    defer allocator.free(french_mille);
    try testing.expectEqualStrings("mille", french_mille);

    const russian_few = try formatAlloc(allocator, 2000, "ru", .{
        .style = .compact,
        .compact_style = .long,
    });
    defer allocator.free(russian_few);
    try testing.expectEqualStrings("2 тысячи", russian_few);

    const russian_many = try formatAlloc(allocator, 5000, "ru", .{
        .style = .compact,
        .compact_style = .long,
    });
    defer allocator.free(russian_many);
    try testing.expectEqualStrings("5 тысяч", russian_many);
}

test "currency display and accounting" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const code = try formatAlloc(allocator, 1234.5, "en", .{
        .style = .currency,
        .currency = "USD",
        .currency_display = .code,
    });
    defer allocator.free(code);
    try testing.expectEqualStrings("USD\u{00a0}1,234.50", code);

    const name = try formatAlloc(allocator, 1234.5, "en", .{
        .style = .currency,
        .currency = "USD",
        .currency_display = .name,
    });
    defer allocator.free(name);
    try testing.expectEqualStrings("1,234.50 US dollars", name);

    const accounting = try formatAlloc(allocator, -1234.5, "en", .{
        .style = .currency,
        .currency = "USD",
        .accounting = true,
    });
    defer allocator.free(accounting);
    try testing.expectEqualStrings("($1,234.50)", accounting);

    const accounting_name = try formatAlloc(allocator, -1234.5, "en", .{
        .style = .currency,
        .currency = "USD",
        .currency_display = .name,
        .accounting = true,
    });
    defer allocator.free(accounting_name);
    try testing.expectEqualStrings("-1,234.50 US dollars", accounting_name);

    const german_code = try formatAlloc(allocator, 1234.5, "de", .{
        .style = .currency,
        .currency = "USD",
        .currency_display = .code,
    });
    defer allocator.free(german_code);
    try testing.expectEqualStrings("1.234,50\u{00a0}USD", german_code);

    const french_name = try formatAlloc(allocator, 1234.5, "fr", .{
        .style = .currency,
        .currency = "USD",
        .currency_display = .name,
    });
    defer allocator.free(french_name);
    try testing.expectEqualStrings(
        "1\u{202f}234,50 dollars des \u{00c9}tats-Unis",
        french_name,
    );

    const japanese_symbol = try formatAlloc(allocator, 1234.5, "ja", .{
        .style = .currency,
        .currency = "JPY",
    });
    defer allocator.free(japanese_symbol);
    try testing.expectEqualStrings("\u{ffe5}1,234", japanese_symbol);

    const japanese_name = try formatAlloc(allocator, 1234.5, "ja", .{
        .style = .currency,
        .currency = "JPY",
        .currency_display = .name,
    });
    defer allocator.free(japanese_name);
    try testing.expectEqualStrings("1,234\u{5186}", japanese_name);

    const chinese_name = try formatAlloc(allocator, 1234.5, "zh", .{
        .style = .currency,
        .currency = "CNY",
        .currency_display = .name,
    });
    defer allocator.free(chinese_name);
    try testing.expectEqualStrings(
        "1,234.50\u{4eba}\u{6c11}\u{5e01}",
        chinese_name,
    );

    const fallback = try formatAlloc(allocator, 1234.5, "en", .{
        .style = .currency,
        .currency = "XYZ",
        .currency_display = .code,
    });
    defer allocator.free(fallback);
    try testing.expectEqualStrings("XYZ\u{00a0}1,234.50", fallback);

    const yen = try formatAlloc(allocator, 1234.5, "en", .{
        .style = .currency,
        .currency = "JPY",
    });
    defer allocator.free(yen);
    try testing.expectEqualStrings("\u{00a5}1,234", yen);

    const won = try formatAlloc(allocator, 1234.5, "en", .{
        .style = .currency,
        .currency = "KRW",
    });
    defer allocator.free(won);
    try testing.expectEqualStrings("\u{20a9}1,234", won);
}

test "number formatting covers additional locales" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const cases = [_]struct {
        value: f64,
        locale: []const u8,
        expected: []const u8,
    }{
        .{ .value = 1234.5, .locale = "de", .expected = "1.234,5" },
        .{ .value = 12345678.5, .locale = "es", .expected = "12.345.678,5" },
        .{ .value = 12345678.5, .locale = "it", .expected = "12.345.678,5" },
        .{ .value = 12345678.5, .locale = "pl", .expected = "12\u{00a0}345\u{00a0}678,5" },
        .{ .value = 1234.5, .locale = "tr", .expected = "1.234,5" },
        .{ .value = 1234.5, .locale = "ko", .expected = "1,234.5" },
        .{ .value = 1234.5, .locale = "hi", .expected = "1,234.5" },
        .{ .value = 12345678.5, .locale = "hi", .expected = "1,23,45,678.5" },
        .{ .value = 12345678.5, .locale = "en-IN", .expected = "1,23,45,678.5" },
        .{ .value = 1234.5, .locale = "fr-CA", .expected = "1\u{00a0}234,5" },
        .{ .value = 1234.5, .locale = "ru", .expected = "1\u{00a0}234,5" },
        .{ .value = 12345678.5, .locale = "pt-PT", .expected = "12\u{00a0}345\u{00a0}678,5" },
        .{ .value = 1234.5, .locale = "nl-BE", .expected = "1.234,5" },
        .{ .value = 1234.5, .locale = "cs", .expected = "1\u{00a0}234,5" },
        .{ .value = 1234.5, .locale = "da", .expected = "1.234,5" },
        .{ .value = 1234.5, .locale = "vi", .expected = "1.234,5" },
        .{ .value = 12345678.5, .locale = "ja", .expected = "12,345,678.5" },
        .{ .value = 12345678.5, .locale = "zh-Hant", .expected = "12,345,678.5" },
    };
    for (cases) |case| {
        const result = try formatAlloc(allocator, case.value, case.locale, .{});
        defer allocator.free(result);
        try testing.expectEqualStrings(case.expected, result);
    }
}

test "number skeletons" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const cases = [_]struct {
        skeleton: []const u8,
        value: f64,
        expected: []const u8,
    }{
        .{ .skeleton = "percent", .value = 0.25, .expected = "0.25%" },
        .{ .skeleton = "currency/USD", .value = 1234.5, .expected = "$1,234.50" },
        .{ .skeleton = "currency/JPY", .value = 1234.5, .expected = "\u{00a5}1,234" },
        .{ .skeleton = "compact-short", .value = 1234567, .expected = "1.2M" },
        .{ .skeleton = "compact-long", .value = 1234, .expected = "1.2 thousand" },
        .{ .skeleton = "scientific", .value = 1234, .expected = "1.234E3" },
        .{ .skeleton = "precision-integer", .value = 1.6, .expected = "2" },
        .{ .skeleton = ".00", .value = 1.2, .expected = "1.20" },
        .{ .skeleton = "group-off", .value = 1234, .expected = "1234" },
        .{
            .skeleton = "currency/USD group-off .00",
            .value = -1234.5,
            .expected = "-$1234.50",
        },
    };
    for (cases) |case| {
        const result = try formatSkeletonAlloc(
            allocator,
            case.value,
            "en",
            case.skeleton,
        );
        defer allocator.free(result);
        try testing.expectEqualStrings(case.expected, result);
    }

    try testing.expectError(
        error.InvalidPattern,
        formatSkeletonAlloc(allocator, 1, "en", "bogus"),
    );
}

test "integer and fraction options" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const integer = try formatIntegerAlloc(allocator, 1234, "en", .{});
    defer allocator.free(integer);
    try testing.expectEqualStrings("1,234", integer);

    const fixed = try formatAlloc(allocator, 1.2, "en", .{
        .min_fraction_digits = 2,
        .max_fraction_digits = 2,
    });
    defer allocator.free(fixed);
    try testing.expectEqualStrings("1.20", fixed);

    const negative = try formatAlloc(allocator, -1234.5, "en", .{});
    defer allocator.free(negative);
    try testing.expectEqualStrings("-1,234.5", negative);

    const polish_small = try formatAlloc(allocator, 1234, "pl", .{});
    defer allocator.free(polish_small);
    try testing.expectEqualStrings("1\u{00a0}234", polish_small);

    const polish_large = try formatAlloc(allocator, 12345, "pl", .{});
    defer allocator.free(polish_large);
    try testing.expectEqualStrings("12\u{00a0}345", polish_large);
}

test "currency conformance" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;
    const fixture = @embedFile("currency_conformance.bin");
    try testing.expect(fixture.len >= 12);
    try testing.expectEqualStrings("CJR1", fixture[0..4]);
    const case_count = std.mem.readInt(u32, fixture[8..12], .little);
    var cursor: usize = 12;
    var failures: usize = 0;
    var total: usize = 0;
    var printed: usize = 0;
    for (0..case_count) |_| {
        const locale_length = fixture[cursor];
        const code_length = fixture[cursor + 1];
        const value: f64 = @bitCast(std.mem.readInt(u64, fixture[cursor + 4 ..][0..8], .little));
        const expected_length = std.mem.readInt(u16, fixture[cursor + 12 ..][0..2], .little);
        cursor += 16;
        const locale_name = fixture[cursor .. cursor + locale_length];
        cursor += locale_length;
        const code = fixture[cursor .. cursor + code_length];
        cursor += code_length;
        const expected = fixture[cursor .. cursor + expected_length];
        cursor += expected_length;
        total += 1;
        const actual = formatAlloc(allocator, value, locale_name, .{
            .style = .currency,
            .currency = code,
        }) catch |err| {
            failures += 1;
            if (printed < 30) {
                printed += 1;
                std.debug.print("currency mismatch {s} {s}: {s}\n", .{ locale_name, code, @errorName(err) });
            }
            continue;
        };
        defer allocator.free(actual);
        if (!std.mem.eql(u8, actual, expected)) {
            failures += 1;
            if (printed < 30) {
                printed += 1;
                std.debug.print(
                    "currency mismatch {s} {s} {d}: got '{s}' expected '{s}'\n",
                    .{ locale_name, code, value, actual, expected },
                );
            }
        }
    }
    std.debug.print("currency conformance: {d}/{d} passed\n", .{ total - failures, total });
    try testing.expect(failures == 0);
}

test "number skeleton conformance" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;
    const fixture = @embedFile("skeleton_conformance.bin");
    try testing.expect(fixture.len >= 12);
    try testing.expectEqualStrings("CJKS", fixture[0..4]);
    const case_count = std.mem.readInt(u32, fixture[8..12], .little);
    var cursor: usize = 12;
    var failures: usize = 0;
    var printed: usize = 0;
    for (0..case_count) |_| {
        const locale_length = fixture[cursor];
        const skeleton_length = fixture[cursor + 1];
        const expected_length = std.mem.readInt(
            u16,
            fixture[cursor + 2 ..][0..2],
            .little,
        );
        const value: f64 = @bitCast(std.mem.readInt(
            u64,
            fixture[cursor + 4 ..][0..8],
            .little,
        ));
        cursor += 16;
        const locale = fixture[cursor .. cursor + locale_length];
        cursor += locale_length;
        const skeleton = fixture[cursor .. cursor + skeleton_length];
        cursor += skeleton_length;
        const expected = fixture[cursor .. cursor + expected_length];
        cursor += expected_length;

        const actual = formatSkeletonAlloc(
            allocator,
            value,
            locale,
            skeleton,
        ) catch |err| {
            failures += 1;
            if (printed < 30) {
                printed += 1;
                std.debug.print(
                    "skeleton error {s} {s} {d}: {s}\n",
                    .{ locale, skeleton, value, @errorName(err) },
                );
            }
            continue;
        };
        defer allocator.free(actual);
        if (!std.mem.eql(u8, actual, expected)) {
            failures += 1;
            if (printed < 30) {
                printed += 1;
                std.debug.print(
                    "skeleton mismatch {s} {s} {d}: got '{s}' expected '{s}'\n",
                    .{ locale, skeleton, value, actual, expected },
                );
            }
        }
    }
    std.debug.print("skeleton conformance: {d}/{d} passed\n", .{
        case_count - failures,
        case_count,
    });
    try testing.expect(failures == 0);
}

test "unit number ranges use plural range categories" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;
    const cases = [_]struct {
        locale: []const u8,
        first: f64,
        second: f64,
        expected: []const u8,
    }{
        .{ .locale = "en", .first = 1, .second = 2, .expected = "1\u{2013}2 days" },
        .{ .locale = "de", .first = 1, .second = 2, .expected = "1\u{2013}2 Tage" },
        .{ .locale = "ru", .first = 1, .second = 2, .expected = "1\u{2013}2 \u{0434}\u{043d}\u{044f}" },
        .{ .locale = "ru", .first = 2, .second = 5, .expected = "2\u{2013}5 \u{0434}\u{043d}\u{0435}\u{0439}" },
        .{ .locale = "ru", .first = 5, .second = 1, .expected = "5\u{2013}1 \u{0434}\u{0435}\u{043d}\u{044c}" },
        .{ .locale = "fr", .first = 1, .second = 2, .expected = "1\u{2013}2\u{00a0}jours" },
    };
    for (cases) |case| {
        const text = try formatRangeAlloc(
            allocator,
            case.first,
            case.second,
            case.locale,
            .{ .number = .{
                .unit_id = "duration-day",
                .unit_style = .long,
            } },
        );
        defer allocator.free(text);
        try testing.expectEqualStrings(case.expected, text);
    }
    const single = try formatRangeAlloc(
        allocator,
        1,
        1,
        "en",
        .{ .number = .{
            .unit_id = "duration-day",
            .unit_style = .long,
        } },
    );
    defer allocator.free(single);
    try testing.expectEqualStrings("1 day", single);
}

test "currency name ranges use plural range categories" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;
    const cases = [_]struct {
        locale: []const u8,
        expected: []const u8,
    }{
        .{ .locale = "en", .expected = "1.00\u{2013}2.00 US dollars" },
        .{ .locale = "de", .expected = "1,00\u{2013}2,00 US-Dollar" },
        .{ .locale = "ru", .expected = "1,00\u{2013}2,00 \u{0434}\u{043e}\u{043b}\u{043b}\u{0430}\u{0440}\u{0430} \u{0421}\u{0428}\u{0410}" },
        .{ .locale = "fr", .expected = "1,00\u{2013}2,00 dollars des \u{00c9}tats-Unis" },
    };
    for (cases) |case| {
        const text = try formatRangeAlloc(
            allocator,
            1,
            2,
            case.locale,
            .{ .number = .{
                .style = .currency,
                .currency = "USD",
                .currency_display = .name,
            } },
        );
        defer allocator.free(text);
        try testing.expectEqualStrings(case.expected, text);
    }
}

test "number range conformance" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;
    const fixture = @embedFile("range_conformance.bin");
    try testing.expect(fixture.len >= 12);
    try testing.expectEqualStrings("CJRF", fixture[0..4]);
    const case_count = std.mem.readInt(u32, fixture[8..12], .little);
    var cursor: usize = 12;
    var failures: usize = 0;
    var printed: usize = 0;
    for (0..case_count) |_| {
        const locale_length = fixture[cursor];
        const skeleton_length = fixture[cursor + 1];
        const collapse_byte = fixture[cursor + 2];
        const identity_byte = fixture[cursor + 3];
        const first: f64 = @bitCast(std.mem.readInt(
            u64,
            fixture[cursor + 4 ..][0..8],
            .little,
        ));
        const second: f64 = @bitCast(std.mem.readInt(
            u64,
            fixture[cursor + 12 ..][0..8],
            .little,
        ));
        const expected_length = std.mem.readInt(
            u16,
            fixture[cursor + 20 ..][0..2],
            .little,
        );
        cursor += 24;
        const locale = fixture[cursor .. cursor + locale_length];
        cursor += locale_length;
        const skeleton = fixture[cursor .. cursor + skeleton_length];
        cursor += skeleton_length;
        const expected = fixture[cursor .. cursor + expected_length];
        cursor += expected_length;

        const number_options = parseSkeleton(skeleton) catch |err| {
            failures += 1;
            if (printed < 30) {
                printed += 1;
                std.debug.print(
                    "range skeleton error {s} {s}: {s}\n",
                    .{ locale, skeleton, @errorName(err) },
                );
            }
            continue;
        };
        const actual = formatRangeAlloc(
            allocator,
            first,
            second,
            locale,
            .{
                .number = number_options,
                .collapse = switch (collapse_byte) {
                    1 => .none,
                    2 => .unit,
                    3 => .all,
                    else => .auto,
                },
                .identity = switch (identity_byte) {
                    0 => .single_value,
                    2 => .approximately,
                    3 => .range,
                    else => .approximately_or_single_value,
                },
            },
        ) catch |err| {
            failures += 1;
            if (printed < 30) {
                printed += 1;
                std.debug.print(
                    "range error {s} {s}: {s}\n",
                    .{ locale, skeleton, @errorName(err) },
                );
            }
            continue;
        };
        defer allocator.free(actual);
        if (!std.mem.eql(u8, actual, expected)) {
            failures += 1;
            if (printed < 30) {
                printed += 1;
                std.debug.print(
                    "range mismatch {s} {s} {d}-{d}: got '{s}' expected '{s}'\n",
                    .{ locale, skeleton, first, second, actual, expected },
                );
            }
        }
    }
    std.debug.print("range conformance: {d}/{d} passed\n", .{
        case_count - failures,
        case_count,
    });
    try testing.expect(failures == 0);
}

test "narrow unit skeleton" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const text = try formatSkeletonAlloc(
        allocator,
        5,
        "en",
        "unit-width-narrow measure-unit/length-meter",
    );
    defer allocator.free(text);
    try testing.expectEqualStrings("5m", text);

    const reversed = try formatSkeletonAlloc(
        allocator,
        5,
        "en",
        "measure-unit/length-meter unit-width-narrow",
    );
    defer allocator.free(reversed);
    try testing.expectEqualStrings("5m", reversed);
}

test "compact ranges keep significant digits" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const text = try formatRangeAlloc(
        allocator,
        1200,
        1500,
        "en",
        .{ .number = .{ .style = .compact } },
    );
    defer allocator.free(text);
    try testing.expectEqualStrings("1.2K \u{2013} 1.5K", text);
}

test "compact plural exponent operand" {
    const testing = @import("std").testing;

    try testing.expectEqual(
        plural.Category.one,
        compactCategory("es", 1, 0, 0, 6, .half_even),
    );
    try testing.expectEqual(
        plural.Category.many,
        compactCategory("es", 2, 0, 0, 6, .half_even),
    );
    try testing.expectEqual(
        plural.Category.other,
        compactCategory("es", 2, 0, 0, 0, .half_even),
    );
}

test "currency cash rounding" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const regular = try formatAlloc(allocator, 1.23, "de", .{
        .style = .currency,
        .currency = "CHF",
    });
    defer allocator.free(regular);
    try testing.expectEqualStrings("1,23\u{00a0}CHF", regular);

    const cash = try formatAlloc(allocator, 1.23, "de", .{
        .style = .currency,
        .currency = "CHF",
        .cash = true,
    });
    defer allocator.free(cash);
    try testing.expectEqualStrings("1,25\u{00a0}CHF", cash);

    const norwegian = try formatAlloc(allocator, 12.6, "nb", .{
        .style = .currency,
        .currency = "NOK",
        .cash = true,
    });
    defer allocator.free(norwegian);
    try testing.expectEqualStrings("13\u{00a0}kr", norwegian);
}

test "number skeleton rounding modes" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;
    const cases = [_]struct {
        skeleton: []const u8,
        value: f64,
        expected: []const u8,
    }{
        .{ .skeleton = "precision-integer rounding-mode-half-even", .value = 2.5, .expected = "2" },
        .{ .skeleton = "precision-integer rounding-mode-half-even", .value = 3.5, .expected = "4" },
        .{ .skeleton = "precision-integer rounding-mode-half-up", .value = 2.5, .expected = "3" },
        .{ .skeleton = "precision-integer rounding-mode-half-up", .value = -2.5, .expected = "-3" },
        .{ .skeleton = "precision-integer rounding-mode-half-down", .value = 2.5, .expected = "2" },
        .{ .skeleton = "precision-integer rounding-mode-half-down", .value = -2.5, .expected = "-2" },
        .{ .skeleton = "precision-integer rounding-mode-up", .value = 1.1, .expected = "2" },
        .{ .skeleton = "precision-integer rounding-mode-up", .value = -1.1, .expected = "-2" },
        .{ .skeleton = "precision-integer rounding-mode-down", .value = 1.9, .expected = "1" },
        .{ .skeleton = "precision-integer rounding-mode-down", .value = -1.9, .expected = "-1" },
        .{ .skeleton = "precision-integer rounding-mode-ceiling", .value = 1.1, .expected = "2" },
        .{ .skeleton = "precision-integer rounding-mode-ceiling", .value = -1.1, .expected = "-1" },
        .{ .skeleton = "precision-integer rounding-mode-floor", .value = 1.9, .expected = "1" },
        .{ .skeleton = "precision-integer rounding-mode-floor", .value = -1.9, .expected = "-2" },
    };
    for (cases) |case| {
        const text = try formatSkeletonAlloc(
            allocator,
            case.value,
            "en",
            case.skeleton,
        );
        defer allocator.free(text);
        try testing.expectEqualStrings(case.expected, text);
    }
}

test "rounding mode unnecessary rejects inexact values" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;
    try testing.expectError(
        error.InvalidPattern,
        formatSkeletonAlloc(
            allocator,
            2.5,
            "en",
            "precision-integer rounding-mode-unnecessary",
        ),
    );
}

test "fast decimal conversion matches the generic parser" {
    const testing = @import("std").testing;
    const fixed = [_][]const u8{
        "0",
        "-0",
        "1",
        "1234567.89",
        ".5",
        "-.5",
        "123.",
        "0.0001",
        "999999999999999",
        "0.000000000000001",
        "1234567890123456",
        "1e3",
        "1,234.5",
    };
    for (fixed) |text| {
        const expected = std.fmt.parseFloat(f64, text) catch continue;
        const actual = parseFloat(text, "en", .{}) orelse continue;
        try testing.expectEqual(expected, actual);
    }

    var state: u32 = 0x12345678;
    var text: [24]u8 = undefined;
    for (0..500) |_| {
        state = state *% 1664525 +% 1013904223;
        const digits = (state >> 16) % 15 + 1;
        var length: usize = 0;
        if (state & 1 != 0) {
            text[length] = '-';
            length += 1;
        }
        state = state *% 1664525 +% 1013904223;
        const integer_digits = (state >> 16) % digits + 1;
        var digit_index: usize = 0;
        while (digit_index < digits) : (digit_index += 1) {
            if (digit_index == integer_digits) {
                text[length] = '.';
                length += 1;
            }
            state = state *% 1664525 +% 1013904223;
            text[length] = '0' + @as(u8, @intCast((state >> 16) % 10));
            length += 1;
        }
        const input = text[0..length];
        const expected = std.fmt.parseFloat(f64, input) catch continue;
        const actual = parseFloat(input, "en", .{}) orelse continue;
        try testing.expectEqual(expected, actual);
    }
}

test "pow10Signed matches std.math.pow" {
    const testing = @import("std").testing;
    var exponent: i32 = -30;
    while (exponent <= 30) : (exponent += 1) {
        const expected = std.math.pow(f64, 10.0, @floatFromInt(exponent));
        try testing.expectEqual(expected, pow10Signed(exponent));
    }
}

test "floorLog10 matches the libm result" {
    const testing = @import("std").testing;
    var state: u64 = 0x9e3779b97f4a7c15;
    for (0..200000) |_| {
        state = state *% 6364136223846793005 +% 1442695040888963407;
        const value: f64 = @bitCast(state);
        if (!std.math.isFinite(value) or value <= 0) continue;
        const expected: i32 = @intFromFloat(@floor(@log10(value)));
        try testing.expectEqual(expected, floorLog10(value));
    }
    const fixed = [_]f64{
        1,                      9.99,                    10,       99.9,   100, 1000, 0.1, 0.01, 1e-300, 1e300,
        1.7976931348623157e308, 2.2250738585072014e-308, 4.9e-324, 5e-324,
    };
    for (fixed) |value| {
        const expected: i32 = @intFromFloat(@floor(@log10(value)));
        try testing.expectEqual(expected, floorLog10(value));
    }
}

test "regional locale data and narrow currency symbols" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const ar_dec = try formatAlloc(allocator, 1234567.5, "ar-EG", .{});
    defer allocator.free(ar_dec);
    try testing.expectEqualStrings("\u{661}\u{66c}\u{662}\u{663}\u{664}\u{66c}\u{665}\u{666}\u{667}\u{66b}\u{665}", ar_dec);

    const ar_cur = try formatAlloc(allocator, 1, "ar-EG", .{
        .style = .currency,
        .currency = "USD",
    });
    defer allocator.free(ar_cur);
    try testing.expectEqualStrings("\u{200f}\u{661}\u{66b}\u{660}\u{660}\u{a0}US$", ar_cur);

    const ar_neg = try formatAlloc(allocator, -12, "ar-EG", .{
        .style = .currency,
        .currency = "USD",
    });
    defer allocator.free(ar_neg);
    try testing.expectEqualStrings("\u{61c}-\u{200f}\u{661}\u{662}\u{66b}\u{660}\u{660}\u{a0}US$", ar_neg);

    const ar_pct = try formatAlloc(allocator, 0.25, "ar-EG", .{ .style = .percent });
    defer allocator.free(ar_pct);
    try testing.expectEqualStrings("\u{662}\u{665}\u{66a}\u{61c}", ar_pct);

    const gb_usd = try formatAlloc(allocator, 1, "en-GB", .{
        .style = .currency,
        .currency = "USD",
    });
    defer allocator.free(gb_usd);
    try testing.expectEqualStrings("US$1.00", gb_usd);

    const gb_narrow = try formatAlloc(allocator, 1, "en-GB", .{
        .style = .currency,
        .currency = "USD",
        .currency_display = .narrow_symbol,
    });
    defer allocator.free(gb_narrow);
    try testing.expectEqualStrings("$1.00", gb_narrow);

    const cad_narrow = try formatAlloc(allocator, 1, "en-US", .{
        .style = .currency,
        .currency = "CAD",
        .currency_display = .narrow_symbol,
    });
    defer allocator.free(cad_narrow);
    try testing.expectEqualStrings("$1.00", cad_narrow);

    const fr_egp_narrow = try formatAlloc(allocator, 1, "fr", .{
        .style = .currency,
        .currency = "EGP",
        .currency_display = .narrow_symbol,
    });
    defer allocator.free(fr_egp_narrow);
    try testing.expectEqualStrings("1,00\u{a0}\u{a3}E", fr_egp_narrow);

    const mx_usd = try formatAlloc(allocator, 1, "es-MX", .{
        .style = .currency,
        .currency = "USD",
    });
    defer allocator.free(mx_usd);
    try testing.expectEqualStrings("USD\u{a0}1.00", mx_usd);

    try testing.expectEqualStrings("arab", defaultNumberingSystem("ar-EG"));
    try testing.expectEqualStrings("latn", defaultNumberingSystem("en-US"));
    try testing.expect(numberingSystemSupported("deva"));
    try testing.expect(!numberingSystemSupported("nope"));
}

test "additional rounding modes and sign display" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const cases = [_]struct {
        value: f64,
        mode: RoundingMode,
        sign: SignMode = .auto,
        expected: []const u8,
    }{
        .{ .value = 1.5, .mode = .half_ceil, .expected = "2" },
        .{ .value = -1.5, .mode = .half_ceil, .expected = "-1" },
        .{ .value = 1.5, .mode = .half_floor, .expected = "1" },
        .{ .value = -1.5, .mode = .half_floor, .expected = "-2" },
        .{ .value = 1.5, .mode = .half_trunc, .expected = "1" },
        .{ .value = -1.5, .mode = .half_trunc, .expected = "-1" },
        .{ .value = -12, .mode = .half_even, .sign = .never, .expected = "12" },
        .{ .value = -0.0, .mode = .half_even, .sign = .negative, .expected = "0" },
        .{ .value = -0.0, .mode = .half_even, .sign = .auto, .expected = "-0" },
    };
    for (cases) |case| {
        const text = try formatAlloc(allocator, case.value, "en", .{
            .max_fraction_digits = 0,
            .min_fraction_digits = 0,
            .rounding_mode = case.mode,
            .sign = case.sign,
        });
        defer allocator.free(text);
        try testing.expectEqualStrings(case.expected, text);
    }
}

test "fields for currency names, compact and scientific" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    var fields: std.ArrayList(NumberFieldPosition) = .empty;
    defer fields.deinit(allocator);

    const name = try formatFieldsAlloc(allocator, 1, "en", .{
        .style = .currency,
        .currency = "USD",
        .currency_display = .name,
    }, &fields);
    defer allocator.free(name);
    try testing.expectEqualStrings("1.00 US dollars", name);
    try testing.expectEqual(@as(usize, 4), fields.items.len);
    try testing.expectEqual(NumberField.currency, fields.items[3].field);

    const compact = try formatFieldsAlloc(allocator, 1234567, "en", .{
        .style = .compact,
    }, &fields);
    defer allocator.free(compact);
    try testing.expectEqualStrings("1.2M", compact);
    try testing.expectEqual(NumberField.compact, fields.items[3].field);

    const scientific = try formatFieldsAlloc(allocator, 1234567, "en", .{
        .style = .scientific,
        .min_fraction_digits = 0,
        .max_fraction_digits = 3,
    }, &fields);
    defer allocator.free(scientific);
    try testing.expectEqualStrings("1.235E6", scientific);
    try testing.expectEqual(@as(usize, 5), fields.items.len);
    try testing.expectEqual(NumberField.exponent_separator, fields.items[3].field);
    try testing.expectEqual(NumberField.exponent_integer, fields.items[4].field);
}

test "big integer digit formatting and plural helpers" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const grouped = try formatDigitsAlloc(
        allocator,
        "12345678901234567890",
        false,
        "de-DE",
        .{},
    );
    defer allocator.free(grouped);
    try testing.expectEqualStrings("12.345.678.901.234.567.890", grouped);

    const currency = try formatDigitsAlloc(allocator, "123", false, "en-US", .{
        .style = .currency,
        .currency = "USD",
    });
    defer allocator.free(currency);
    try testing.expectEqualStrings("$123.00", currency);

    const percent = try formatDigitsAlloc(allocator, "123", false, "en-US", .{
        .style = .percent,
    });
    defer allocator.free(percent);
    try testing.expectEqualStrings("12,300%", percent);

    const name = try formatDigitsAlloc(allocator, "123", false, "en-US", .{
        .style = .currency,
        .currency = "USD",
        .currency_display = .name,
    });
    defer allocator.free(name);
    try testing.expectEqualStrings("123.00 US dollars", name);

    try testing.expectEqual(
        plural.Category.other,
        pluralCategoryForValue("en-US", 1, .{
            .min_fraction_digits = 1,
            .max_fraction_digits = 1,
        }),
    );
    try testing.expectEqual(
        plural.Category.one,
        pluralCategoryForValue("en-US", 1, .{
            .min_fraction_digits = 0,
            .max_fraction_digits = 3,
        }),
    );

    const arabic = try formatAsciiDigitsAlloc(allocator, "1:02:03", "ar-EG", null);
    defer allocator.free(arabic);
    try testing.expectEqualStrings("\u{0661}:\u{0660}\u{0662}:\u{0660}\u{0663}", arabic);

    const latn = try formatAsciiDigitsAlloc(allocator, "1:02:03", "ar-EG", "latn");
    defer allocator.free(latn);
    try testing.expectEqualStrings("1:02:03", latn);

    const deva = try formatAsciiDigitsAlloc(allocator, "12:34", "hi-IN", "deva");
    defer allocator.free(deva);
    try testing.expectEqualStrings("\u{0967}\u{0968}:\u{0969}\u{096A}", deva);
}
