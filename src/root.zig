//! icuz — Unicode Character Database and UAX algorithms for Zig.
//!
//! The public surface is intentionally organized by Unicode algorithm family.
//! Data is embedded and versioned; consumers should use the namespaces below
//! rather than importing generated tables directly.

pub const unicode_version = [3]u8{ 17, 0, 0 };

/// Standard Unicode aggregate. This is the compatibility entry point for
/// consumers that want the historical flat surface.
pub const unicode = @import("unicode/root.zig");

pub const properties = @import("unicode/properties.zig");
pub const normalization = @import("unicode/normalization/root.zig");
pub const normalization_boundary = @import("unicode/normalization/boundary.zig");
pub const case = @import("unicode/case/root.zig");
pub const name = @import("unicode/name.zig");
pub const set = @import("unicode/set.zig");
pub const utf16 = @import("unicode/utf16.zig");
pub const collation = @import("unicode/collation/root.zig");
pub const search = @import("unicode/search.zig");
pub const locale = @import("unicode/locale.zig");
pub const spoof = @import("unicode/spoof.zig");
pub const idna = @import("unicode/idna.zig");
pub const plural = @import("unicode/format/plurals.zig");
pub const plural_ranges = @import("unicode/format/plural_ranges.zig");
pub const number = @import("unicode/format/number.zig");
pub const date = @import("unicode/format/dates.zig");
pub const message = @import("unicode/format/message.zig");
pub const message2 = @import("unicode/format/message2.zig");
pub const choice = @import("unicode/format/choice.zig");
pub const ChoiceFormat = choice.ChoiceFormat;
pub const select_format = @import("unicode/format/select_format.zig");
pub const SelectFormat = select_format.SelectFormat;
pub const plural_format = @import("unicode/format/plural_format.zig");
pub const PluralFormat = plural_format.PluralFormat;
pub const decimal = @import("unicode/format/decimal.zig");
pub const DecimalFormat = decimal.DecimalFormat;
pub const list = @import("unicode/format/list.zig");
pub const durations = @import("unicode/format/durations.zig");
pub const relative = @import("unicode/format/relative.zig");
pub const units = @import("unicode/format/units.zig");
pub const charset = @import("unicode/charset.zig");
pub const charset_detection = @import("unicode/charset/detect.zig");
pub const transliterate = @import("unicode/transliterate.zig");
pub const shape = @import("unicode/shape/root.zig");
pub const pattern_generator = @import("unicode/format/pattern_generator.zig");
pub const time_scale = @import("unicode/format/time_scale.zig");
pub const regex = @import("unicode/regex/root.zig");
pub const resource = @import("unicode/resource/res.zig");
pub const ResourceBundle = resource.ResourceBundle;
pub const bundle_set = @import("unicode/resource/bundle_set.zig");
pub const BundleSet = bundle_set.BundleSet;
pub const BundleSource = bundle_set.Source;
pub const data_package = @import("unicode/resource/data.zig");
pub const DataPackage = data_package.DataPackage;
pub const region = @import("unicode/locale/region.zig");
pub const locale_data = @import("unicode/locale/data.zig");
pub const locale_metadata = @import("unicode/locale/metadata.zig");
pub const charset_selector = @import("unicode/charset/selector.zig");
pub const char_iterator = @import("unicode/char_iterator.zig");
pub const enumeration = @import("unicode/enumeration.zig");
pub const field_iterator = @import("unicode/format/field_iterator.zig");

pub const Regex = regex.Regex;
pub const RegexMatcher = regex.Matcher;
pub const RegexFlags = regex.Flags;
pub const Region = region.Region;
pub const RegionType = region.RegionType;
pub const LocaleData = locale_data.LocaleData;
pub const ConverterSelector = charset_selector.ConverterSelector;
pub const UnicodeSetIterator = unicode.UnicodeSetIterator;
pub const CharIterator = unicode.CharIterator;
pub const StringEnumeration = unicode.StringEnumeration;
pub const NumberFieldIterator = unicode.NumberFieldIterator;
pub const DateFieldIterator = unicode.DateFieldIterator;
pub const calendar_preferences = @import("unicode/format/calendar_preferences.zig");
pub const break_rules = @import("unicode/break_rules.zig");
pub const bidi = @import("unicode/bidi/paragraph.zig");
pub const script = @import("unicode/script/root.zig");
pub const script_extensions = @import("unicode/script_extensions/root.zig");
pub const joining = @import("unicode/joining.zig");
pub const vertical = @import("unicode/vertical/root.zig");
pub const mark = @import("unicode/mark/root.zig");
pub const scalar = @import("unicode/scalar/root.zig");
pub const scalar_cursor = @import("unicode/scalar/cursor.zig");
pub const grapheme = @import("unicode/grapheme/iterator.zig");
pub const word = @import("unicode/word/iterator.zig");
pub const word_cursor = @import("unicode/word/cursor.zig");
pub const sentence = @import("unicode/sentence/iterator.zig");
pub const sentence_cursor = @import("unicode/sentence/cursor.zig");
pub const line_break = @import("unicode/line_break/root.zig");

pub const canonical = struct {
    pub const combining_class = @import("unicode/canonical/combining_class.zig");
    pub const decomposition = @import("unicode/canonical/decomposition.zig");
};

test {
    _ = unicode;
    _ = line_break;
    _ = spoof;
    _ = search;
    _ = locale;
    _ = message2;
    _ = @import("unicode/tests/cursor_segmentation_tests.zig");
}
