//! CLDR 48 relative-time formatting.

const std = @import("std");
const data = @import("relative_data.zig");
const misc = @import("misc.zig");
const number = @import("number.zig");
const plural = @import("plurals.zig");

pub const Unit = enum { year, quarter, month, week, day, hour, minute, second };

pub const Numeric = enum {
    /// Use "yesterday"/"today"/"tomorrow" style text for -1/0/1.
    auto,
    /// Always use a numeric pattern such as "in 1 day" or "1 day ago".
    always,
};

pub const Style = enum { long, short, narrow };

pub const Options = struct {
    numeric: Numeric = .auto,
    style: Style = .long,
    numbering_system: ?[]const u8 = null,
};

pub const Error = error{ OutOfMemory, InvalidPattern, MissingCurrency };

fn fieldFor(locale_data: *const data.Locale, unit_index: usize, style: Style) data.Field {
    return switch (style) {
        .long => locale_data.fields[unit_index],
        .short => locale_data.short_fields[unit_index] orelse
            locale_data.fields[unit_index],
        .narrow => locale_data.narrow_fields[unit_index] orelse
            locale_data.short_fields[unit_index] orelse
            locale_data.fields[unit_index],
    };
}

fn isSmallInteger(value: f64) bool {
    return value == @floor(value) and value >= -1 and value <= 1;
}

fn isNegative(value: f64) bool {
    return value < 0 or
        (value == 0 and (@as(u64, @bitCast(value)) >> 63) != 0);
}

/// Relative text for numeric "auto" at -1/0/1, or null when the locale has no
/// dedicated text and numeric patterns should be used.
pub fn autoTextFor(
    locale_name: []const u8,
    value: f64,
    unit: Unit,
    style: Style,
) ?[]const u8 {
    _ = style;
    if (!isSmallInteger(value)) return null;
    const locale_data = misc.findLocale(data.locales, locale_name) orelse
        misc.findLocale(data.locales, "en").?;
    // Relative-type text ("yesterday") always comes from the long field, as
    // in ICU's RelativeDateTimeFormatter.
    const text_field = locale_data.fields[@intFromEnum(unit)];
    const integer: i64 = @intFromFloat(value);
    if (integer == -1 and text_field.past_relative.len != 0) {
        return text_field.past_relative;
    }
    if (integer == 0 and text_field.now_relative.len != 0) {
        return text_field.now_relative;
    }
    if (integer == 1 and text_field.future_relative.len != 0) {
        return text_field.future_relative;
    }
    return null;
}

/// Numeric relative pattern for a value, unit, style and plural category.
pub fn patternFor(
    locale_name: []const u8,
    value: f64,
    unit: Unit,
    style: Style,
    category: plural.Category,
) []const u8 {
    const locale_data = misc.findLocale(data.locales, locale_name) orelse
        misc.findLocale(data.locales, "en").?;
    const field = fieldFor(locale_data, @intFromEnum(unit), style);
    const patterns = if (isNegative(value)) field.past else field.future;
    var pattern = patterns[@intFromEnum(category)];
    if (pattern.len == 0) pattern = patterns[@intFromEnum(plural.Category.other)];
    return pattern;
}

/// Number options used inside relative-time patterns.
pub fn numberOptions(options: Options) number.Options {
    var result = number.Options{};
    result.style = .decimal;
    result.min_fraction_digits = 0;
    result.max_fraction_digits = 3;
    result.rounding_mode = .half_even;
    result.use_grouping = true;
    result.grouping = .locale;
    result.sign = .never;
    result.numbering_system = options.numbering_system;
    return result;
}

pub fn formatAlloc(
    allocator: std.mem.Allocator,
    value: f64,
    unit: Unit,
    locale: []const u8,
    options: Options,
) Error![]u8 {
    if (options.numeric == .auto) {
        if (autoTextFor(locale, value, unit, options.style)) |text| {
            return allocator.dupe(u8, text);
        }
    }
    const magnitude = @abs(value);
    const number_options = numberOptions(options);
    const category = number.pluralCategoryForValue(
        locale,
        magnitude,
        number_options,
    );
    const pattern = patternFor(
        locale,
        value,
        unit,
        options.style,
        category,
    );
    var fields: std.ArrayList(number.NumberFieldPosition) = .empty;
    defer fields.deinit(allocator);
    const number_text = try number.formatFieldsAlloc(
        allocator,
        magnitude,
        locale,
        number_options,
        &fields,
    );
    defer allocator.free(number_text);
    return misc.replacePlaceholderAlloc(allocator, pattern, number_text);
}

test "relative time quarters, rounding and numbering systems" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;
    const quarter_auto = try formatAlloc(
        allocator,
        -1,
        .quarter,
        "en",
        .{},
    );
    defer allocator.free(quarter_auto);
    try testing.expectEqualStrings("last quarter", quarter_auto);
    const quarter_future = try formatAlloc(
        allocator,
        2,
        .quarter,
        "en",
        .{ .numeric = .always },
    );
    defer allocator.free(quarter_future);
    try testing.expectEqualStrings("in 2 quarters", quarter_future);
    const quarter_short = try formatAlloc(
        allocator,
        3,
        .quarter,
        "en",
        .{ .numeric = .always, .style = .short },
    );
    defer allocator.free(quarter_short);
    try testing.expectEqualStrings("in 3 qtrs.", quarter_short);
    const rounded = try formatAlloc(
        allocator,
        1.0004,
        .day,
        "en",
        .{ .numeric = .always },
    );
    defer allocator.free(rounded);
    try testing.expectEqualStrings("in 1 day", rounded);
    const tie = try formatAlloc(
        allocator,
        1.2345,
        .day,
        "en",
        .{ .numeric = .always },
    );
    defer allocator.free(tie);
    try testing.expectEqualStrings("in 1.234 days", tie);
    const neg_zero = try formatAlloc(
        allocator,
        -0.0,
        .day,
        "en",
        .{ .numeric = .always },
    );
    defer allocator.free(neg_zero);
    try testing.expectEqualStrings("0 days ago", neg_zero);
    const neg_zero_auto = try formatAlloc(
        allocator,
        -0.0,
        .day,
        "en",
        .{ .numeric = .auto },
    );
    defer allocator.free(neg_zero_auto);
    try testing.expectEqualStrings("today", neg_zero_auto);
    const arabic_digits = try formatAlloc(
        allocator,
        2,
        .day,
        "en-US",
        .{ .numeric = .always, .numbering_system = "arab" },
    );
    defer allocator.free(arabic_digits);
    try testing.expectEqualStrings("in \u{662} days", arabic_digits);
}

test "relative time formatting" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const cases = [_]struct {
        value: f64,
        unit: Unit,
        locale: []const u8,
        expected: []const u8,
    }{
        .{ .value = -1, .unit = .day, .locale = "en", .expected = "yesterday" },
        .{ .value = 0, .unit = .day, .locale = "en", .expected = "today" },
        .{ .value = 1, .unit = .day, .locale = "en", .expected = "tomorrow" },
        .{ .value = 3, .unit = .day, .locale = "en", .expected = "in 3 days" },
        .{ .value = -5, .unit = .day, .locale = "en", .expected = "5 days ago" },
        .{ .value = -1, .unit = .hour, .locale = "en", .expected = "1 hour ago" },
        .{ .value = 2, .unit = .month, .locale = "en", .expected = "in 2 months" },
        .{ .value = 1.5, .unit = .hour, .locale = "en", .expected = "in 1.5 hours" },
        .{ .value = -2, .unit = .day, .locale = "ru", .expected = "2 дня назад" },
        .{ .value = -5, .unit = .day, .locale = "ru", .expected = "5 дней назад" },
        .{ .value = -1, .unit = .day, .locale = "ru", .expected = "вчера" },
        .{ .value = -3, .unit = .day, .locale = "zh", .expected = "3天前" },
        .{ .value = 3, .unit = .day, .locale = "zh", .expected = "3天后" },
    };

    for (cases) |case| {
        const result = try formatAlloc(
            allocator,
            case.value,
            case.unit,
            case.locale,
            .{},
        );
        defer allocator.free(result);
        try testing.expectEqualStrings(case.expected, result);
    }

    const numeric = try formatAlloc(
        allocator,
        -1,
        .day,
        "en",
        .{ .numeric = .always },
    );
    defer allocator.free(numeric);
    try testing.expectEqualStrings("1 day ago", numeric);

    const russian_numeric = try formatAlloc(
        allocator,
        -1,
        .day,
        "ru",
        .{ .numeric = .always },
    );
    defer allocator.free(russian_numeric);
    try testing.expectEqualStrings("1 день назад", russian_numeric);

    const fallback = try formatAlloc(
        allocator,
        3,
        .day,
        "en-GB",
        .{},
    );
    defer allocator.free(fallback);
    try testing.expectEqualStrings("in 3 days", fallback);
}

test "relative time covers additional locales" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const cases = [_]struct {
        value: f64,
        unit: Unit,
        locale: []const u8,
        expected: []const u8,
    }{
        .{ .value = 3, .unit = .day, .locale = "de", .expected = "in 3 Tagen" },
        .{ .value = -5, .unit = .day, .locale = "de", .expected = "vor 5 Tagen" },
        .{ .value = -1, .unit = .day, .locale = "de", .expected = "gestern" },
        .{ .value = 3, .unit = .day, .locale = "es", .expected = "dentro de 3 d\u{00ED}as" },
        .{ .value = -5, .unit = .day, .locale = "es", .expected = "hace 5 d\u{00ED}as" },
        .{ .value = 3, .unit = .day, .locale = "pl", .expected = "za 3 dni" },
        .{ .value = -5, .unit = .day, .locale = "pl", .expected = "5 dni temu" },
        .{ .value = 3, .unit = .day, .locale = "tr", .expected = "3 g\u{00FC}n sonra" },
        .{ .value = -5, .unit = .day, .locale = "tr", .expected = "5 g\u{00FC}n \u{00F6}nce" },
        .{ .value = 3, .unit = .day, .locale = "ko", .expected = "3\u{C77C} \u{D6C4}" },
        .{ .value = -5, .unit = .day, .locale = "ko", .expected = "5\u{C77C} \u{C804}" },
        .{ .value = 3, .unit = .day, .locale = "it", .expected = "tra 3 giorni" },
        .{ .value = 3, .unit = .day, .locale = "nl", .expected = "over 3 dagen" },
    };
    for (cases) |case| {
        const result = try formatAlloc(
            allocator,
            case.value,
            case.unit,
            case.locale,
            .{},
        );
        defer allocator.free(result);
        try testing.expectEqualStrings(case.expected, result);
    }
}

test "relative time styles" {
    const testing = @import("std").testing;
    const allocator = testing.allocator;

    const french_short = try formatAlloc(
        allocator,
        2,
        .day,
        "fr",
        .{ .numeric = .always, .style = .short },
    );
    defer allocator.free(french_short);
    try testing.expectEqualStrings("dans 2\u{00a0}j", french_short);

    const french_long = try formatAlloc(
        allocator,
        2,
        .day,
        "fr",
        .{ .numeric = .always, .style = .long },
    );
    defer allocator.free(french_long);
    try testing.expectEqualStrings("dans 2 jours", french_long);

    const french_narrow = try formatAlloc(
        allocator,
        2,
        .day,
        "fr",
        .{ .numeric = .always, .style = .narrow },
    );
    defer allocator.free(french_narrow);
    try testing.expectEqualStrings("+2 j", french_narrow);

    // Relative-type text stays long regardless of the requested width.
    const french_yesterday = try formatAlloc(
        allocator,
        -1,
        .day,
        "fr",
        .{ .style = .narrow },
    );
    defer allocator.free(french_yesterday);
    try testing.expectEqualStrings("hier", french_yesterday);

    const english_narrow = try formatAlloc(
        allocator,
        2,
        .day,
        "en",
        .{ .numeric = .always, .style = .narrow },
    );
    defer allocator.free(english_narrow);
    try testing.expectEqualStrings("in 2d", english_narrow);

    // German has no explicit short field; it falls back to the long one.
    const german_short = try formatAlloc(
        allocator,
        2,
        .day,
        "de",
        .{ .numeric = .always, .style = .short },
    );
    defer allocator.free(german_short);
    try testing.expectEqualStrings("in 2 Tagen", german_short);
}
