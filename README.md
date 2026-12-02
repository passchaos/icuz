# icuz

`icuz` is a pure-Zig Unicode Character Database and UAX algorithm library. It
provides the Unicode primitives that text, font, editor, and inference stacks
need — properties, normalization, case mapping, segmentation, collation,
charset conversion, transliteration, IDNA, spoof detection, and CLDR
formatting — without a C toolchain or a font/layout engine.

Data is embedded and version-pinned to Unicode 17.0.0 and CLDR 48. Every
algorithm ships with ICU 78 differential or official conformance fixtures.

## Highlights

- Unicode 17 scalar properties, aliases, scripts, script extensions, and
  character names.
- UAX #9 bidi, #14 line break, #15 normalization, #24 script runs, #29
  segmentation, and #50 vertical orientation.
- Simple and full case mapping with Final_Sigma, Turkic, and Lithuanian
  rules, plus an ICU-style `Edits` recorder.
- CLDR 48 root and locale collation (147 tailorings), sort keys, and
  locale-aware search.
- ICU-compatible charset converters (UTF-8/16/32, DBCS, single-byte, and
  stateful) with caller-buffer entries.
- Transliteration: compiled CLDR transforms plus a runtime ICU-rule engine.
- UTS #46 IDNA, UTS #39 confusable detection, and the ICU `uspoof` checker.
- CLDR plurals, numbers, dates, calendars, messages, lists, units, and
  resource bundles.
- ICU `uregex`-compatible regular expressions.
- Zero C dependencies; embedded, versioned data and fixtures.

See [docs/features.md](docs/features.md) for the complete inventory.

## Quick start

Add the package to `build.zig.zon`:

```zig
.dependencies = .{
    .icuz = .{ .path = "../icuz" },
},
```

and import the module:

```zig
const std = @import("std");
const icuz = @import("icuz");

pub fn main() !void {
    const allocator = std.heap.smp_allocator;
    var buffer = std.ArrayList(u8).empty;
    defer buffer.deinit(allocator);

    _ = try icuz.normalization.normalizeFormInto(
        allocator,
        "Cafe\u{0301}",
        .nfc,
        &buffer,
    );
    std.debug.print("{s}\n", .{buffer.items}); // Café

    buffer.clearRetainingCapacity();
    try icuz.case.foldInto(allocator, "Straße", &buffer);
    std.debug.print("{s}\n", .{buffer.items}); // strasse
}
```

Runnable programs live in [`examples/`](examples); build them with
`zig build examples` or run them all with `zig build run-examples`.

## API conventions

- Entry points come in three shapes: `*Alloc` returns an owned slice,
  `*Into` appends to a caller-owned `std.ArrayList` and keeps its capacity,
  and `*ResultAlloc`/`*Result` returns a struct with the text plus flags
  such as `had_error`.
- Algorithms ICU defines over UTF-16 have a `utf16` namespace or a
  `*Utf16*` entry point; the UTF-8 forms are convenience wrappers.
- Options are plain structs with defaults; see each namespace's `Options`.
- `*AssumeValid` entry points skip UTF-8 validation in release builds.
- Errors are explicit error sets; charset converters also support
  `on_error = .replace`, `.ignore`, and `.strict`.

See [docs/api-conventions.md](docs/api-conventions.md) for details.

## Documentation

- [docs/README.md](docs/README.md) — documentation index.
- [docs/features.md](docs/features.md) — complete feature coverage.
- [docs/api-conventions.md](docs/api-conventions.md) — naming, ownership,
  and error conventions.
- [docs/benchmarks.md](docs/benchmarks.md) — how to run and read the
  benchmarks.
- [docs/performance-notes.md](docs/performance-notes.md) — implementation
  notes behind the fast paths.
- [docs/performance/](docs/performance/) — fair-contract profiles against
  ICU 78.3, simdutf comparisons, and per-change measurements.
- [docs/transliteration_remaining.md](docs/transliteration_remaining.md) —
  remaining transliteration work.

## Build

```sh
zig build test
zig build unicode-verify
zig build examples
zig build run-examples
zig build bench
zig build bench-collation
zig build bench-collation-build
zig build bench-utf8-build
zig build bench-utf16-build
```

`unicode-verify` checks committed blob headers, layouts, hashes, generated
sources, generator pins, and provenance without requiring an external UCD
checkout. `examples` builds the sample programs in [`examples/`](examples) and
`run-examples` builds and runs them.

`bench` builds a `ReleaseFast` microbenchmark executable and reports the best
of several trials for scalar properties, segmentation, normalization, and case
mapping. Run it on an idle machine when comparing changes; the harness prints
ns/op for scalar lookups and ns/byte plus MB/s for text pipelines.
`bench-collation` is the same harness restricted to the collation, case, and
UTF-8 decode rows, optionally filtered by an exact row name, so a single
change can be measured and profiled without running the whole suite.
`bench-collation-build` installs that executable for CPU-pinned measurements
without pinning the compiler as well.
`bench-utf8-build` installs a file-driven validation benchmark; its comparison
driver sends identical inputs to icuz and simdutf and records raw samples,
input hashes, and binary hashes. See
[`docs/performance/utf8-validation-2026-11-26.md`](docs/performance/utf8-validation-2026-11-26.md).
The expanded short-input profile compares against simdutf 9.5.0 in
[`docs/performance/utf8-short-validation-2026-11-26.md`](docs/performance/utf8-short-validation-2026-11-26.md).
`bench-utf16-build` installs the strict conversion benchmark. Its profile in
[`docs/performance/utf16-conversion-2026-11-26.md`](docs/performance/utf16-conversion-2026-11-26.md)
compares allocating APIs separately from reused caller buffers against
simdutf 9.5.0 and ICU 78.3.
The [variable-width follow-up](docs/performance/utf16-variable-width-2026-11-26.md)
compares directly with `7f3939c` and interleaves libraries for each corpus.
The [ASCII and batched-decoding profile](docs/performance/utf16-ascii-batches-2026-11-26.md)
includes both predecessors and measures the sixteen-scalar Latin decoder.
The [mixed-window profile](docs/performance/utf16-mixed-windows-2026-11-26.md)
records general UTF-8 windows and continuous BMP/surrogate conversion.
The [packing profile](docs/performance/utf16-packing-2026-11-26.md)
measures smaller BMP tables, shared lane-store bounds, and direct surrogate encoding.
The [sparse-run profile](docs/performance/utf16-sparse-runs-2026-11-26.md)
adds deterministic irregular inputs through 64 KiB and measures specialized ASCII runs.
The [unified-window profile](docs/performance/utf8-unified-windows-2026-11-26.md)
records lower branch-miss counts and shared BMP/supplementary decoding.
The [phase-switch profile](docs/performance/utf-phase-switching-2026-11-26.md)
adds dense-to-sparse and sparse-to-dense inputs, adaptive UTF-16 runs, and
density-gated UTF-8 window reentry after ASCII prefixes.
The [sixteen-unit BMP profile](docs/performance/utf-bmp-16unit-2026-11-27.md)
measures the wide mixed-run packer and the stripped benchmark configuration.
The [ICU 78.3 suite validation](docs/performance/icu78-suite-validation-2026-11-27.md)
re-checks every fair-comparison row against the latest ICU release.
The [UTF-16 validation profile](docs/performance/utf16-validation-2026-11-27.md)
adds the pair-mask validator and its simdutf comparison.

## Performance

icuz leads ICU 78.3 on all 83 fair-contract rows in the current profile:
median 2.73x, geometric mean 3.97x, with 23 rows at 5x or more. The
thinnest same-contract margins are Arabic shaping (UTF-16 into) 1.53x,
case fold mixed (UTF-16) 1.56x, UCA Swedish sort-key reuse 1.56x,
and IDNA ToUnicode 1.57x. See the [fair-contract profile](docs/performance/icu78-suite-fair-contract-2026-12-02.md)
for the full table, method, and raw samples.

## Non-goals for 0.1

`icuz` is not a drop-in ICU replacement. Its transliteration support is a
compiled rule-table engine covering the constructs listed above plus a
runtime ICU-rule interpreter that runs embedded `::Transform;` (including
normalization and Any-Case) directives as pipeline steps. In the reverse
direction, rules with captures or context are rejected, matching ICU's rule
parser, which also refuses to compile them. Display/layout tailoring is also
out of scope. Collation supports root ordering plus CLDR
standard and common
non-standard tailorings, including locale `caseFirst`, backwards secondary
ordering, and parametric script reordering. Consumers that need those
features should build them on top of `icuz` or use a dedicated library.

Cangjie-specific shaping, editor word selection, Latin display composition,
and OpenType script-tag policy deliberately live in the consuming libraries,
not in `icuz`.

## Data provenance

Generated tables and conformance fixtures contain derived Unicode data. See
`THIRD_PARTY_NOTICES.md` and `licenses/Unicode-3.0.txt`.
