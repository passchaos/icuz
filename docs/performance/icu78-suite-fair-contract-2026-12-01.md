# ICU 78.3 fair-contract re-profile, 2026-12-01

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. The earlier
profiles matched some normalization rows against the UTF-8 API, which
overstated several margins and hid one real loss: the same-contract NFC
Japanese row was 0.89x before this pass. This profile matches every
normalization, isNormalized, and case row to the same-contract UTF-16
API, adds the missing UTF-16 ASCII and isNormalized rows, and includes
two new fast paths: the vectorized NFC kana/CJK quick check and the
Georgian run in `isNormalizedUtf16`.

All 81 mapped rows lead. The former Japanese loss is now 7.5x, the
Chinese UTF-16 row is 8.1x, and isNormalized Georgian (0.72x before the
Georgian run) is 2.3x. The thinnest rows are Arabic shaping 1.16x and
UCA sort key mixed (reuse) 1.17x.

## Method

- Intel Core i9-13900K, logical CPU 4, Linux x86-64. icuz built with
  `zig build bench-build` (ReleaseFast), unstripped. ICU 78.3 is the
  conda-forge package `icu-78.3-h33c6efd_0` built with GCC 13
  `-O2 -std=c++17`.
- Three alternating rounds of each binary; every row reports the
  minimum across rounds. Both harnesses generate identical inputs and
  divide by the UTF-8 byte length.
- The ICU harness is unchanged (`bench/icu_bench.cpp` `6baac05f...`);
  the icuz harness adds the three missing UTF-16 rows and is
  `bench/bench.zig` `34ea49ae...`.
- The fused UTF-8 and UTF-16 normalization entries are pinned to a
  64-byte boundary. The host was loaded for part of the pass (load
  average around five), so rows within ten percent are treated as
  parity.
- [Raw samples](icu78-suite-fair-contract-2026-12-01.json) record all
  three rounds, harness hashes, output hashes, and the ICU package
  path.

## Results

Values are the minimum across rounds. Ratio is ICU divided by icuz, so
values above one mean icuz is faster.

### Normalization and case

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| NFC ASCII (utf16 reuse) | 0.090 ns/B | 0.500 ns/B | 5.56x |
| NFC mixed (utf16 reuse) | 0.856 ns/B | 1.355 ns/B | 1.58x |
| NFC Chinese (utf16 reuse) | 0.048 ns/B | 0.390 ns/B | 8.12x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.377 ns/B | 7.54x |
| NFC jamo (utf16 reuse) | 0.812 ns/B | 1.097 ns/B | 1.35x |
| NFC e+marks (utf16 reuse) | 4.458 ns/B | 8.922 ns/B | 2.00x |
| NFC Georgian (utf16 reuse) | 0.167 ns/B | 0.397 ns/B | 2.38x |
| NFC Hebrew (utf16 reuse) | 0.377 ns/B | 0.635 ns/B | 1.68x |
| NFC Arabic (utf16 reuse) | 0.210 ns/B | 0.538 ns/B | 2.56x |
| NFC Devanagari (utf16 reuse) | 0.261 ns/B | 0.514 ns/B | 1.97x |
| NFC Thai (utf16 reuse) | 0.289 ns/B | 0.532 ns/B | 1.84x |
| NFC Amharic (utf16 reuse) | 0.245 ns/B | 0.489 ns/B | 2.00x |
| NFC Korean (utf16 reuse) | 0.353 ns/B | 0.475 ns/B | 1.35x |
| isNormalized ASCII (utf16) | 0.051 ns/B | 0.397 ns/B | 7.78x |
| isNormalized mixed (utf16) | 0.311 ns/B | 0.819 ns/B | 2.63x |
| isNormalized Chinese (utf16) | 0.154 ns/B | 0.460 ns/B | 2.99x |
| isNormalized Georgian (utf16) | 0.149 ns/B | 0.342 ns/B | 2.30x |
| lower ASCII (utf16) | 0.113 ns/B | 0.866 ns/B | 7.66x |
| lower mixed (utf16) | 0.594 ns/B | 0.941 ns/B | 1.58x |
| case fold mixed (utf16) | 0.702 ns/B | 1.056 ns/B | 1.50x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.927 ns/B | 13.041 ns/B | 14.07x |
| grapheme mixed | 2.113 ns/B | 7.682 ns/B | 3.64x |
| word ASCII | 1.635 ns/B | 6.250 ns/B | 3.82x |
| word mixed | 4.020 ns/B | 8.534 ns/B | 2.12x |
| word Thai dictionary | 7.804 ns/B | 18.389 ns/B | 2.36x |
| word CJK dictionary | 14.350 ns/B | 39.588 ns/B | 2.76x |
| line break mixed | 2.563 ns/B | 3.564 ns/B | 1.39x |
| line break ASCII | 2.735 ns/B | 4.343 ns/B | 1.59x |
| line break Chinese | 2.395 ns/B | 4.757 ns/B | 1.99x |
| sentence mixed | 1.603 ns/B | 2.785 ns/B | 1.74x |
| sentence ASCII | 1.387 ns/B | 3.676 ns/B | 2.65x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.158 ns/B | 8.215 ns/B | 3.81x |
| UCA sort key mixed (reuse) | 5.536 ns/B | 6.490 ns/B | 1.17x |
| UCA sort key Swedish (reuse) | 5.528 ns/B | 7.221 ns/B | 1.31x |
| UCA sort key German phonebook | 5.710 ns/B | 9.856 ns/B | 1.73x |
| UCA sort key Chinese pinyin | 1.360 ns/B | 3.448 ns/B | 2.54x |
| UCA sort key mixed (utf16) | 5.149 ns/B | 6.490 ns/B | 1.26x |
| UCA sort key Swedish (utf16) | 5.143 ns/B | 7.221 ns/B | 1.40x |
| UCA sort key Chinese pinyin (utf16) | 1.422 ns/B | 3.448 ns/B | 2.42x |
| UCA compare mixed (assume valid) | 11.026 ns/op | 51.574 ns/op | 4.68x |
| UCA compare mixed early (assume valid) | 3.763 ns/op | 9.105 ns/op | 2.42x |
| UCA compare Swedish (assume valid) | 6.013 ns/op | 135.629 ns/op | 22.56x |
| UCA compare mixed (utf16) | 5.262 ns/op | 51.574 ns/op | 9.80x |
| UCA compare mixed early (utf16) | 2.758 ns/op | 9.105 ns/op | 3.30x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.816 ns/B | 1.080 ns/B | 1.32x |
| UTF-8 -> GBK Chinese | 0.801 ns/B | 1.240 ns/B | 1.55x |
| UTF-8 -> EUC-KR Korean | 0.757 ns/B | 1.247 ns/B | 1.65x |
| GBK -> UTF-8 Chinese | 1.345 ns/B | 2.441 ns/B | 1.81x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.371 ns/B | 3.07x |
| GBK -> UTF-16LE Chinese | 0.672 ns/B | 2.299 ns/B | 3.42x |
| UTF-8 -> UTF-32LE ASCII | 0.119 ns/B | 3.075 ns/B | 25.84x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.323 ns/B | 30.66x |
| UTF-16LE -> UTF-32LE ASCII | 0.184 ns/B | 0.525 ns/B | 2.85x |
| UTF-16LE -> UTF-32LE Chinese | 0.063 ns/B | 0.179 ns/B | 2.84x |
| UTF-32LE -> UTF-16LE ASCII | 0.240 ns/B | 0.589 ns/B | 2.45x |
| UTF-32LE -> UTF-16LE Chinese | 0.093 ns/B | 0.260 ns/B | 2.80x |
| windows-1252 -> UTF-8 accents | 0.658 ns/B | 1.176 ns/B | 1.79x |
| UTF-8 -> windows-1252 accents | 0.851 ns/B | 1.141 ns/B | 1.34x |
| IBM866 -> UTF-8 Russian | 0.526 ns/B | 1.109 ns/B | 2.11x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.355 ns/op | 6.002 ns/op | 16.91x |
| Script | 0.354 ns/op | 7.531 ns/op | 21.27x |
| Canonical_Combining_Class | 0.354 ns/op | 8.576 ns/op | 24.23x |
| UnicodeSet contains | 0.451 ns/op | 17.334 ns/op | 38.43x |
| UnicodeSet closeOver Alphabetic | 396.580 ns/op | 109557.432 ns/op | 276.26x |
| search word | 19.458 ns/op | 389.299 ns/op | 20.01x |
| search missing | 101.937 ns/op | 3253.122 ns/op | 31.91x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 8.763 ns/B | 182.170 ns/B | 20.79x |
| Greek-Latin-BGN | 11.834 ns/B | 78.716 ns/B | 6.65x |
| Katakana-Latin-BGN | 16.439 ns/B | 45.905 ns/B | 2.79x |
| Amharic-Latin-BGN | 9.923 ns/B | 28.652 ns/B | 2.89x |
| Russian-Latin-BGN | 13.884 ns/B | 48.692 ns/B | 3.51x |
| Ukrainian-Latin-BGN | 11.584 ns/B | 44.196 ns/B | 3.82x |
| Arabic shaping | 4.045 ns/B | 4.685 ns/B | 1.16x |
| Arabic shaping (utf16) | 3.581 ns/B | 4.685 ns/B | 1.31x |
| spoof bidi skeleton | 97.509 ns/op | 292.587 ns/op | 3.00x |
| idna toASCII | 207.901 ns/op | 333.667 ns/op | 1.60x |
| idna toUnicode | 128.725 ns/op | 191.949 ns/op | 1.49x |
| plural en | 10.544 ns/op | 42.846 ns/op | 4.06x |
| date full format | 62.687 ns/op | 1136.539 ns/op | 18.13x |
| char name | 18.514 ns/op | 55.002 ns/op | 2.97x |
| find by name | 125.340 ns/op | 37098.338 ns/op | 295.98x |

## Contract notes

- The normalization and case rows above use the same UTF-16 contract as
  ICU. The UTF-8 rows in the earlier profiles measure the convenience
  API and are not comparable to `unorm2_normalize`; where both were
  reported, the UTF-16 row is the fair one.
- The ICU harness has one Chinese normalization row (`NFC chinese_long`)
  and one isNormalized row per text; the icuz harness now has the
  matching UTF-16 rows, so the mapping no longer duplicates the
  Georgian row or omits Chinese.
- The NFC Japanese and Chinese wins come from the vectorized quick
  check: under NFC the kana, CJK punctuation, ideograph, and fullwidth
  blocks are inert except U+302A..U+302F and U+3099/U+309A, so runs are
  checked sixteen units at a time. The Georgian win comes from a
  space-bridging run in `isNormalizedUtf16` that skips the per-unit
  page-table inert test.

## Validation

- Debug test step: 543 passed, two environment-gated skips (545 total).
- ReleaseSafe native: 545 passed.
- The thousand-case mixed-script differential test compares the UTF-16
  path against the codepoint path for all four forms and now includes
  Georgian letters, U+10FC, and the block edges. An explicit test pins
  dakuten composition, the NFC block edges, and the vector-window
  boundary.
- `zig fmt --check` is clean.

## Reproduce

```sh
zig build bench-build
taskset -c 4 zig-out/bin/icuz-bench > icuz.txt
ICU=/home/passchaos/.cache/rattler/cache/bld/pkgs/icu-78.3-h33c6efd_0
g++ -O2 -std=c++17 -I$ICU/include -L$ICU/lib -Wl,-rpath,$ICU/lib \
  -o /tmp/icu_bench78 bench/icu_bench.cpp -licuuc -licui18n -licudata
taskset -c 4 /tmp/icu_bench78 > icu78.txt
```

Run both binaries three times in alternating order on the same CPU and
take the per-row minimum.
