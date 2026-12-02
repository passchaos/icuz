# API conventions

## Namespaces

`icuz` organizes its public surface by Unicode algorithm family, mirroring
ICU where an ICU API exists:

- `properties`, `script`, `script_extensions`, `name`
- `normalization`, `normalization_boundary`, `case`
- `bidi`, `joining`, `shape`
- `collation`, `search`
- `charset`, `charset_detection`, `charset_selector`
- `transliterate`, `break_rules`
- `idna`, `spoof`
- `locale`, `region`, `locale_data`, `locale_metadata`
- `plural`, `number`, `date`, `message`, `message2`, `list`, `relative`,
  `units`, `decimal`, `choice`, `select_format`, `plural_format`
- `regex`, `resource`, `bundle_set`, `data_package`
- `utf16`, `set`, `trie`, `enumeration`, `field_iterator`

The flat `icuz.unicode` namespace remains as a compatibility aggregate.

## Entry-point shapes

Most algorithms expose three entry points:

- `*Alloc(allocator, ...) []T` allocates and returns an owned result. Free it
  with the same allocator.
- `*Into(allocator, ..., output: *std.ArrayList(T))` appends to a
  caller-owned list and reuses its capacity across calls. Entry points that
  document buffer preservation shrink the list back to its prior length when
  they return an error.
- `*ResultAlloc` / `*Result` return a struct with the converted text plus
  flags. IDNA uses `Result{ .text, .had_error }`.

`*AssumeValid` variants skip UTF-8 validation in release builds; only call
them when the input has already been validated.

## UTF-8 and UTF-16

ICU defines several algorithms over UTF-16 (`unorm2_normalize`,
`u_strToLower`, `u_shapeArabic`, `ucol_getSortKey`). Those have UTF-16 entry
points, either in a `utf16` namespace (`case.utf16.foldInto`) or as a
`*Utf16*` name (`normalization.normalizeUtf16Into`,
`shape.shapeArabicUtf16Into`). The UTF-8 forms are convenience wrappers and
include the conversion cost, so they are not directly comparable to the
UTF-16 ICU API.

IDNA follows ICU's `uidna_nameToASCII_UTF8`/`nameToUnicode_UTF8` contract:
`idna.toAsciiInto` and `idna.toUnicodeInto` take UTF-8 domains and append the
UTF-8 result.

## Options

Options are plain structs with defaults:

```zig
var collator = icuz.collation.Collator.init(.{ .locale = "sv" });
try icuz.charset.convertInto(
    allocator,
    input,
    .utf8,
    .shift_jis,
    &output,
    .{ .on_error = .replace },
);
```

`Options.fromRaw`/`toRaw` decode and encode ICU flag bitmasks where ICU
defines one (shaping, charset conversion, collation attributes).

## Errors

Error sets are explicit and stable per family, for example
`error.InvalidUtf8`, `error.InvalidUtf16`, `error.UnmappableCharacter`, and
`error.InvalidSequence`. Charset converters also accept an `on_error` mode
(`.replace`, `.ignore`, `.strict`) so callers can choose between replacement
characters and hard failures.

## Memory

- Returned slices are owned by the caller.
- `Into` entry points never take ownership of the caller's list.
- Reusing one list across calls keeps its allocated capacity.
- `std.heap.smp_allocator`, an arena, or any `std.mem.Allocator` works; the
  embedded tables need no runtime initialization.

## Versioning

`icuz.unicode_version` reports the embedded Unicode version. Generated data
and fixtures are committed with provenance headers and checked by
`zig build unicode-verify`.
