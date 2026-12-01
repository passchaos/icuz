# ICU 78.3 fair-contract re-profile, 2026-12-01

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. `u_shapeArabic`
writes into a caller buffer, so the fair shaping row is
`shapeArabicUtf16Into`. The earlier profiles matched some rows against
the wrong contract, which overstated several margins and hid one real
loss: the same-contract NFC Japanese row was 0.89x before this pass.
This profile matches every normalization, isNormalized, case, and
shaping row to the same-contract API, adds the missing UTF-16 rows,
and includes the fast paths added in this campaign: the vectorized NFC
kana/CJK and Hangul quick checks, the jamo run composers, the Georgian
normalized check, the CJK-gated NFD answer, the exact UTF-16 shaping
allocation, and the decomposing-form fast path.

All 81 mapped rows lead. The former Japanese loss is now 7.5x, Chinese
UTF-16 is 8.3x, Korean UTF-16 is 11.9x, jamo UTF-16 is 2.1x, UCA sort
key mixed (utf16) is 1.54x, Arabic shaping (utf16 into) is 1.35x, and
isNormalized Georgian is 2.3x. The thinnest same-contract rows are
Arabic shaping (utf16 into) 1.35x and UCA sort key mixed (utf16) 1.54x;
the UTF-8 convenience rows for the same texts are slower and therefore
conservative.

## Method

- Intel Core i9-13900K, logical CPU 4, Linux x86-64. icuz built with
  `zig build bench-build` (ReleaseFast), unstripped. ICU 78.3 is the
  conda-forge package `icu-78.3-h33c6efd_0` built with GCC 13
  `-O2 -std=c++17`.
- Three alternating rounds of each binary; every row reports the
  minimum across rounds. Both harnesses generate identical inputs and
  divide by the UTF-8 byte length.
- The ICU harness is unchanged (`bench/icu_bench.cpp` `6baac05f...`);
  the icuz harness adds the missing UTF-16 rows and the caller-buffer
  shaping rows and is `bench/bench.zig` `34ea49ae...`.
- The fused UTF-8 and UTF-16 normalization entries are pinned to a
  64-byte boundary. The host was loaded for part of the pass (load
  average around five), so rows within ten percent are treated as
  parity.
- [Raw samples](icu78-suite-fair-contract-2026-12-01.json) record all
  three rounds, harness hashes, output hashes, and the ICU package
  path.
- The shaping rows are the noisiest in the suite. Five repeat runs of
  the same binary spread 3.45-3.82 ns/B for the allocating UTF-16 row
  and 3.48-3.78 for the caller-buffer row, while the ICU row stayed at
  4.77-4.80; the 1.35-1.38x margin is stable within the parity band.

## Results

Values are the minimum across rounds. Ratio is ICU divided by icuz, so
values above one mean icuz is faster.

### Normalization and case

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| NFC ASCII (utf16 reuse) | 0.090 ns/B | 0.497 ns/B | 5.52x |
| NFC mixed (utf16 reuse) | 0.841 ns/B | 1.371 ns/B | 1.63x |
| NFC Chinese (utf16 reuse) | 0.047 ns/B | 0.391 ns/B | 8.32x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.376 ns/B | 7.52x |
| NFC jamo (utf16 reuse) | 0.510 ns/B | 1.092 ns/B | 2.14x |
| NFC e+marks (utf16 reuse) | 4.453 ns/B | 8.922 ns/B | 2.00x |
| NFC Georgian (utf16 reuse) | 0.165 ns/B | 0.393 ns/B | 2.38x |
| NFC Hebrew (utf16 reuse) | 0.381 ns/B | 0.622 ns/B | 1.63x |
| NFC Arabic (utf16 reuse) | 0.210 ns/B | 0.545 ns/B | 2.60x |
| NFC Devanagari (utf16 reuse) | 0.201 ns/B | 0.515 ns/B | 2.56x |
| NFC Thai (utf16 reuse) | 0.240 ns/B | 0.524 ns/B | 2.18x |
| NFC Amharic (utf16 reuse) | 0.210 ns/B | 0.520 ns/B | 2.48x |
| NFC Korean (utf16 reuse) | 0.041 ns/B | 0.488 ns/B | 11.90x |
| isNormalized ASCII (utf16) | 0.051 ns/B | 0.399 ns/B | 7.82x |
| isNormalized mixed (utf16) | 0.309 ns/B | 0.807 ns/B | 2.61x |
| isNormalized Chinese (utf16) | 0.154 ns/B | 0.461 ns/B | 2.99x |
| isNormalized Georgian (utf16) | 0.149 ns/B | 0.339 ns/B | 2.28x |
| lower ASCII (utf16) | 0.114 ns/B | 0.892 ns/B | 7.82x |
| lower mixed (utf16) | 0.595 ns/B | 0.917 ns/B | 1.54x |
| case fold mixed (utf16) | 0.703 ns/B | 1.020 ns/B | 1.45x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.888 ns/B | 12.790 ns/B | 14.40x |
| grapheme mixed | 2.107 ns/B | 7.714 ns/B | 3.66x |
| word ASCII | 1.622 ns/B | 6.280 ns/B | 3.87x |
| word mixed | 4.078 ns/B | 8.499 ns/B | 2.08x |
| word Thai dictionary | 7.837 ns/B | 18.260 ns/B | 2.33x |
| word CJK dictionary | 14.455 ns/B | 39.136 ns/B | 2.71x |
| line break mixed | 2.565 ns/B | 3.563 ns/B | 1.39x |
| line break ASCII | 2.691 ns/B | 4.359 ns/B | 1.62x |
| line break Chinese | 2.388 ns/B | 4.759 ns/B | 1.99x |
| sentence mixed | 1.560 ns/B | 2.809 ns/B | 1.80x |
| sentence ASCII | 1.335 ns/B | 3.681 ns/B | 2.76x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.158 ns/B | 8.227 ns/B | 3.81x |
| UCA sort key mixed (reuse) | 4.554 ns/B | 6.540 ns/B | 1.44x |
| UCA sort key Swedish (reuse) | 5.430 ns/B | 7.274 ns/B | 1.34x |
| UCA sort key German phonebook | 5.780 ns/B | 9.744 ns/B | 1.69x |
| UCA sort key Chinese pinyin | 1.306 ns/B | 3.397 ns/B | 2.60x |
| UCA sort key mixed (utf16) | 4.240 ns/B | 6.540 ns/B | 1.54x |
| UCA sort key Swedish (utf16) | 5.072 ns/B | 7.274 ns/B | 1.43x |
| UCA sort key Chinese pinyin (utf16) | 1.105 ns/B | 3.397 ns/B | 3.07x |
| UCA compare mixed (assume valid) | 10.273 ns/op | 50.969 ns/op | 4.96x |
| UCA compare mixed early (assume valid) | 4.014 ns/op | 9.315 ns/op | 2.32x |
| UCA compare Swedish (assume valid) | 6.013 ns/op | 135.809 ns/op | 22.59x |
| UCA compare mixed (utf16) | 5.027 ns/op | 50.969 ns/op | 10.14x |
| UCA compare mixed early (utf16) | 2.767 ns/op | 9.315 ns/op | 3.37x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.817 ns/B | 1.076 ns/B | 1.32x |
| UTF-8 -> GBK Chinese | 0.799 ns/B | 1.231 ns/B | 1.54x |
| UTF-8 -> EUC-KR Korean | 0.748 ns/B | 1.247 ns/B | 1.67x |
| GBK -> UTF-8 Chinese | 1.344 ns/B | 2.443 ns/B | 1.82x |
| UTF-16LE -> UTF-8 Chinese | 0.122 ns/B | 0.371 ns/B | 3.04x |
| GBK -> UTF-16LE Chinese | 0.671 ns/B | 2.302 ns/B | 3.43x |
| UTF-8 -> UTF-32LE ASCII | 0.113 ns/B | 3.070 ns/B | 27.17x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.351 ns/B | 30.86x |
| UTF-16LE -> UTF-32LE ASCII | 0.186 ns/B | 0.525 ns/B | 2.82x |
| UTF-16LE -> UTF-32LE Chinese | 0.075 ns/B | 0.181 ns/B | 2.41x |
| UTF-32LE -> UTF-16LE ASCII | 0.253 ns/B | 0.591 ns/B | 2.34x |
| UTF-32LE -> UTF-16LE Chinese | 0.094 ns/B | 0.267 ns/B | 2.84x |
| windows-1252 -> UTF-8 accents | 0.666 ns/B | 1.165 ns/B | 1.75x |
| UTF-8 -> windows-1252 accents | 0.776 ns/B | 1.145 ns/B | 1.48x |
| IBM866 -> UTF-8 Russian | 0.503 ns/B | 1.093 ns/B | 2.17x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.354 ns/op | 5.981 ns/op | 16.90x |
| Script | 0.354 ns/op | 7.476 ns/op | 21.12x |
| Canonical_Combining_Class | 0.354 ns/op | 8.569 ns/op | 24.21x |
| UnicodeSet contains | 0.451 ns/op | 17.298 ns/op | 38.35x |
| UnicodeSet closeOver Alphabetic | 382.495 ns/op | 109338.565 ns/op | 285.86x |
| search word | 18.574 ns/op | 382.775 ns/op | 20.61x |
| search missing | 140.090 ns/op | 3278.130 ns/op | 23.40x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 9.021 ns/B | 182.624 ns/B | 20.24x |
| Greek-Latin-BGN | 11.749 ns/B | 78.956 ns/B | 6.72x |
| Katakana-Latin-BGN | 16.276 ns/B | 45.811 ns/B | 2.81x |
| Amharic-Latin-BGN | 9.243 ns/B | 28.635 ns/B | 3.10x |
| Russian-Latin-BGN | 13.607 ns/B | 48.530 ns/B | 3.57x |
| Ukrainian-Latin-BGN | 11.429 ns/B | 44.108 ns/B | 3.86x |
| Arabic shaping (utf16 into) | 3.535 ns/B | 4.777 ns/B | 1.35x |
| Arabic shaping (utf16) | 3.493 ns/B | 4.777 ns/B | 1.37x |
| Arabic shaping (into) | 4.091 ns/B | 4.777 ns/B | 1.17x |
| Arabic shaping | 4.092 ns/B | 4.777 ns/B | 1.17x |
| spoof bidi skeleton | 97.119 ns/op | 292.957 ns/op | 3.02x |
| idna toASCII | 205.797 ns/op | 333.222 ns/op | 1.62x |
| idna toUnicode | 128.697 ns/op | 192.961 ns/op | 1.50x |
| plural en | 10.222 ns/op | 43.800 ns/op | 4.28x |
| date full format | 62.980 ns/op | 1134.144 ns/op | 18.01x |
| char name | 18.511 ns/op | 54.370 ns/op | 2.94x |
| find by name | 124.017 ns/op | 37017.894 ns/op | 298.49x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows in the earlier profiles measure the
  convenience API and are not comparable to `unorm2_normalize`; where
  both were reported, the UTF-16 row is the fair one.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows. The UTF-8 rows are
  slower, so the same-contract margins are at least the listed values;
  UCA sort key mixed (utf16) is 1.54x and the Chinese pinyin row is
  2.96x.
- The shaping rows list the caller-buffer entries (same contract as
  `u_shapeArabic`) and the allocating entries. Arabic shaping (utf16
  into) is 1.35x; the allocating entries are slower and therefore
  conservative.
- The segmentation, transliteration, and search rows compare icuz's
  UTF-8 API (its only API for those algorithms) with ICU's UTF-16
  break iterator, transliterator, and search APIs. icuz performs the
  UTF-8 decoding as part of the measured work, so those margins are
  conservative rather than inflated. Charset rows use byte contracts
  on both sides, and property rows use scalar contracts.
- The NFC Japanese, Chinese, and Korean wins come from the vectorized
  quick check: under NFC the kana, CJK punctuation, ideograph, and
  fullwidth blocks are inert except U+302A..U+302F and U+3099/U+309A,
  and precomposed Hangul syllables plus ASCII are inert starters, so
  those runs are checked sixteen units at a time. The jamo rows use the
  run composers, the Georgian row uses the space-bridging run in
  `isNormalizedUtf16`, CJK-leading UTF-16 sort keys skip the NFD rescan
  when every decoded scalar is inert, the UTF-16 shaping result is
  allocated exactly, and the decomposing-form normalization copies
  inert runs directly and orders marks in a small stack buffer.

## Validation

- Debug test step: 544 passed, two environment-gated skips (546 total).
- ReleaseSafe native: 546 passed.
- The thousand-case mixed-script differential test compares the UTF-16
  path against the codepoint path for all four forms. A dedicated
  differential test compares the decomposing fast path against the
  segment engine on 2000 random sequences per form and covers the
  long-mark fallback. The ICU Arabic shaping conformance cases run
  through the allocating and caller-buffer entries for both encodings.
  Explicit tests pin dakuten composition, Hangul runs, jamo bridges,
  the NFC block edges, and the vector-window boundary.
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
