# ICU 78.3 fair-contract re-profile, 2026-12-01

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. The earlier
profiles matched some normalization rows against the UTF-8 API, which
overstated several margins and hid one real loss: the same-contract NFC
Japanese row was 0.89x before this pass. This profile matches every
normalization, isNormalized, and case row to the same-contract UTF-16
API, adds the missing UTF-16 ASCII and isNormalized rows, and includes
three fast paths: the vectorized NFC kana/CJK quick check, the
Hangul-led run in the same quick check, and the Georgian run in
`isNormalizedUtf16`.

All 81 mapped rows lead. The former Japanese loss is now 7.5x, the
Chinese UTF-16 row is 8.1x, Korean UTF-16 is 11.7x, and isNormalized
Georgian (0.72x before the Georgian run) is 2.3x. The thinnest
same-contract rows are UCA sort key mixed (utf16) 1.24x and Arabic
shaping (utf16) 1.30x; the UTF-8 convenience rows for the same texts
are slower and therefore conservative.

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
| NFC ASCII (utf16 reuse) | 0.092 ns/B | 0.495 ns/B | 5.38x |
| NFC mixed (utf16 reuse) | 0.877 ns/B | 1.392 ns/B | 1.59x |
| NFC Chinese (utf16 reuse) | 0.047 ns/B | 0.389 ns/B | 8.28x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.375 ns/B | 7.50x |
| NFC jamo (utf16 reuse) | 0.813 ns/B | 1.114 ns/B | 1.37x |
| NFC e+marks (utf16 reuse) | 4.460 ns/B | 8.931 ns/B | 2.00x |
| NFC Georgian (utf16 reuse) | 0.170 ns/B | 0.394 ns/B | 2.32x |
| NFC Hebrew (utf16 reuse) | 0.378 ns/B | 0.622 ns/B | 1.65x |
| NFC Arabic (utf16 reuse) | 0.210 ns/B | 0.552 ns/B | 2.63x |
| NFC Devanagari (utf16 reuse) | 0.259 ns/B | 0.524 ns/B | 2.02x |
| NFC Thai (utf16 reuse) | 0.297 ns/B | 0.479 ns/B | 1.61x |
| NFC Amharic (utf16 reuse) | 0.234 ns/B | 0.471 ns/B | 2.01x |
| NFC Korean (utf16 reuse) | 0.041 ns/B | 0.478 ns/B | 11.66x |
| isNormalized ASCII (utf16) | 0.051 ns/B | 0.399 ns/B | 7.82x |
| isNormalized mixed (utf16) | 0.312 ns/B | 0.811 ns/B | 2.60x |
| isNormalized Chinese (utf16) | 0.154 ns/B | 0.463 ns/B | 3.01x |
| isNormalized Georgian (utf16) | 0.149 ns/B | 0.356 ns/B | 2.39x |
| lower ASCII (utf16) | 0.111 ns/B | 0.900 ns/B | 8.11x |
| lower mixed (utf16) | 0.594 ns/B | 0.951 ns/B | 1.60x |
| case fold mixed (utf16) | 0.703 ns/B | 1.037 ns/B | 1.48x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.887 ns/B | 13.039 ns/B | 14.70x |
| grapheme mixed | 2.117 ns/B | 7.764 ns/B | 3.67x |
| word ASCII | 1.634 ns/B | 6.212 ns/B | 3.80x |
| word mixed | 4.014 ns/B | 8.495 ns/B | 2.12x |
| word Thai dictionary | 7.779 ns/B | 18.446 ns/B | 2.37x |
| word CJK dictionary | 14.401 ns/B | 39.462 ns/B | 2.74x |
| line break mixed | 2.557 ns/B | 3.550 ns/B | 1.39x |
| line break ASCII | 2.679 ns/B | 4.349 ns/B | 1.62x |
| line break Chinese | 2.395 ns/B | 4.771 ns/B | 1.99x |
| sentence mixed | 1.586 ns/B | 2.775 ns/B | 1.75x |
| sentence ASCII | 1.378 ns/B | 3.690 ns/B | 2.68x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.136 ns/B | 8.156 ns/B | 3.82x |
| UCA sort key mixed (reuse) | 5.574 ns/B | 6.520 ns/B | 1.17x |
| UCA sort key Swedish (reuse) | 5.515 ns/B | 7.266 ns/B | 1.32x |
| UCA sort key German phonebook | 5.762 ns/B | 9.899 ns/B | 1.72x |
| UCA sort key Chinese pinyin | 1.363 ns/B | 3.431 ns/B | 2.52x |
| UCA sort key mixed (utf16) | 5.261 ns/B | 6.520 ns/B | 1.24x |
| UCA sort key Swedish (utf16) | 5.174 ns/B | 7.266 ns/B | 1.40x |
| UCA sort key Chinese pinyin (utf16) | 1.427 ns/B | 3.431 ns/B | 2.40x |
| UCA compare mixed (assume valid) | 10.525 ns/op | 51.290 ns/op | 4.87x |
| UCA compare mixed early (assume valid) | 3.764 ns/op | 9.038 ns/op | 2.40x |
| UCA compare Swedish (assume valid) | 6.013 ns/op | 135.650 ns/op | 22.56x |
| UCA compare mixed (utf16) | 5.013 ns/op | 51.290 ns/op | 10.23x |
| UCA compare mixed early (utf16) | 2.758 ns/op | 9.038 ns/op | 3.28x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.818 ns/B | 1.073 ns/B | 1.31x |
| UTF-8 -> GBK Chinese | 0.800 ns/B | 1.221 ns/B | 1.53x |
| UTF-8 -> EUC-KR Korean | 0.758 ns/B | 1.245 ns/B | 1.64x |
| GBK -> UTF-8 Chinese | 1.346 ns/B | 2.439 ns/B | 1.81x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.370 ns/B | 3.06x |
| GBK -> UTF-16LE Chinese | 0.675 ns/B | 2.288 ns/B | 3.39x |
| UTF-8 -> UTF-32LE ASCII | 0.118 ns/B | 3.077 ns/B | 26.08x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.340 ns/B | 30.78x |
| UTF-16LE -> UTF-32LE ASCII | 0.178 ns/B | 0.525 ns/B | 2.95x |
| UTF-16LE -> UTF-32LE Chinese | 0.074 ns/B | 0.180 ns/B | 2.43x |
| UTF-32LE -> UTF-16LE ASCII | 0.251 ns/B | 0.588 ns/B | 2.34x |
| UTF-32LE -> UTF-16LE Chinese | 0.093 ns/B | 0.273 ns/B | 2.94x |
| windows-1252 -> UTF-8 accents | 0.672 ns/B | 1.167 ns/B | 1.74x |
| UTF-8 -> windows-1252 accents | 0.752 ns/B | 1.132 ns/B | 1.51x |
| IBM866 -> UTF-8 Russian | 0.551 ns/B | 1.093 ns/B | 1.98x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.354 ns/op | 5.993 ns/op | 16.93x |
| Script | 0.355 ns/op | 7.527 ns/op | 21.20x |
| Canonical_Combining_Class | 0.355 ns/op | 8.576 ns/op | 24.16x |
| UnicodeSet contains | 0.452 ns/op | 17.314 ns/op | 38.31x |
| UnicodeSet closeOver Alphabetic | 378.440 ns/op | 109325.600 ns/op | 288.88x |
| search word | 19.037 ns/op | 390.587 ns/op | 20.52x |
| search missing | 131.244 ns/op | 3277.870 ns/op | 24.98x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 8.687 ns/B | 182.667 ns/B | 21.03x |
| Greek-Latin-BGN | 11.957 ns/B | 78.996 ns/B | 6.61x |
| Katakana-Latin-BGN | 16.530 ns/B | 46.118 ns/B | 2.79x |
| Amharic-Latin-BGN | 9.946 ns/B | 28.642 ns/B | 2.88x |
| Russian-Latin-BGN | 13.852 ns/B | 48.536 ns/B | 3.50x |
| Ukrainian-Latin-BGN | 11.643 ns/B | 44.405 ns/B | 3.81x |
| Arabic shaping | 4.033 ns/B | 4.722 ns/B | 1.17x |
| Arabic shaping (utf16) | 3.635 ns/B | 4.722 ns/B | 1.30x |
| spoof bidi skeleton | 96.922 ns/op | 292.951 ns/op | 3.02x |
| idna toASCII | 203.008 ns/op | 333.013 ns/op | 1.64x |
| idna toUnicode | 129.357 ns/op | 193.558 ns/op | 1.50x |
| plural en | 10.504 ns/op | 44.490 ns/op | 4.24x |
| date full format | 62.916 ns/op | 1141.651 ns/op | 18.15x |
| char name | 18.512 ns/op | 54.167 ns/op | 2.93x |
| find by name | 127.778 ns/op | 37157.204 ns/op | 290.80x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows in the earlier profiles measure the
  convenience API and are not comparable to `unorm2_normalize`; where
  both were reported, the UTF-16 row is the fair one.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows. The UTF-8 rows are
  slower, so the same-contract margins are at least the listed values;
  the thinnest same-contract collation row is UCA sort key mixed
  (utf16) at 1.24x.
- The shaping table likewise lists the UTF-16 row (same contract as
  `u_shapeArabic`) and the UTF-8 convenience row; the same-contract
  Arabic shaping margin is 1.30x.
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
  those runs are checked sixteen units at a time. The Georgian win
  comes from a space-bridging run in `isNormalizedUtf16` that skips the
  per-unit page-table inert test.

## Validation

- Debug test step: 543 passed, two environment-gated skips (545 total).
- ReleaseSafe native: 545 passed.
- The thousand-case mixed-script differential test compares the UTF-16
  path against the codepoint path for all four forms and includes
  Georgian letters, U+10FC, the Hangul syllables and jamo, and the
  block edges. Explicit tests pin dakuten composition, Hangul runs with
  ASCII punctuation, trailing jamo T composition, marks after ASCII or
  a space, the NFC block edges, and the vector-window boundary.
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
