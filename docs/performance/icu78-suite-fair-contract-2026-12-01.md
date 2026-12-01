# ICU 78.3 fair-contract re-profile, 2026-12-01

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. The earlier
profiles matched some normalization rows against the UTF-8 API, which
overstated several margins and hid one real loss: the same-contract NFC
Japanese row was 0.89x before this pass. This profile matches every
normalization, isNormalized, and case row to the same-contract UTF-16
API, adds the missing UTF-16 ASCII and isNormalized rows, and includes
four fast paths: the vectorized NFC kana/CJK quick check, the Hangul-led
run in the same quick check, the batched jamo run in the UTF-16 fused
scan, and the Georgian run in `isNormalizedUtf16`.

All 81 mapped rows lead. The former Japanese loss is now 7.5x, Chinese
UTF-16 is 8.3x, Korean UTF-16 is 12.3x, jamo UTF-16 is 2.05x, and
isNormalized Georgian (0.72x before the Georgian run) is 2.3x. The
thinnest same-contract rows are UCA sort key mixed (utf16) 1.28x and
Arabic shaping (utf16) 1.32x; the UTF-8 convenience rows for the same
texts are slower and therefore conservative.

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
| NFC ASCII (utf16 reuse) | 0.089 ns/B | 0.490 ns/B | 5.51x |
| NFC mixed (utf16 reuse) | 0.861 ns/B | 1.370 ns/B | 1.59x |
| NFC Chinese (utf16 reuse) | 0.047 ns/B | 0.390 ns/B | 8.30x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.374 ns/B | 7.48x |
| NFC jamo (utf16 reuse) | 0.535 ns/B | 1.096 ns/B | 2.05x |
| NFC e+marks (utf16 reuse) | 4.438 ns/B | 8.914 ns/B | 2.01x |
| NFC Georgian (utf16 reuse) | 0.166 ns/B | 0.392 ns/B | 2.36x |
| NFC Hebrew (utf16 reuse) | 0.381 ns/B | 0.641 ns/B | 1.68x |
| NFC Arabic (utf16 reuse) | 0.211 ns/B | 0.552 ns/B | 2.62x |
| NFC Devanagari (utf16 reuse) | 0.201 ns/B | 0.506 ns/B | 2.52x |
| NFC Thai (utf16 reuse) | 0.241 ns/B | 0.509 ns/B | 2.11x |
| NFC Amharic (utf16 reuse) | 0.222 ns/B | 0.513 ns/B | 2.31x |
| NFC Korean (utf16 reuse) | 0.041 ns/B | 0.505 ns/B | 12.32x |
| isNormalized ASCII (utf16) | 0.056 ns/B | 0.393 ns/B | 7.02x |
| isNormalized mixed (utf16) | 0.309 ns/B | 0.856 ns/B | 2.77x |
| isNormalized Chinese (utf16) | 0.155 ns/B | 0.472 ns/B | 3.05x |
| isNormalized Georgian (utf16) | 0.152 ns/B | 0.348 ns/B | 2.29x |
| lower ASCII (utf16) | 0.106 ns/B | 0.897 ns/B | 8.46x |
| lower mixed (utf16) | 0.601 ns/B | 0.952 ns/B | 1.58x |
| case fold mixed (utf16) | 0.702 ns/B | 1.042 ns/B | 1.48x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.898 ns/B | 12.864 ns/B | 14.33x |
| grapheme mixed | 2.109 ns/B | 7.575 ns/B | 3.59x |
| word ASCII | 1.645 ns/B | 6.249 ns/B | 3.80x |
| word mixed | 4.025 ns/B | 8.541 ns/B | 2.12x |
| word Thai dictionary | 7.768 ns/B | 18.390 ns/B | 2.37x |
| word CJK dictionary | 14.353 ns/B | 39.331 ns/B | 2.74x |
| line break mixed | 2.539 ns/B | 3.550 ns/B | 1.40x |
| line break ASCII | 2.732 ns/B | 4.318 ns/B | 1.58x |
| line break Chinese | 2.396 ns/B | 4.737 ns/B | 1.98x |
| sentence mixed | 1.586 ns/B | 2.754 ns/B | 1.74x |
| sentence ASCII | 1.363 ns/B | 3.690 ns/B | 2.71x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.125 ns/B | 8.070 ns/B | 3.80x |
| UCA sort key mixed (reuse) | 5.532 ns/B | 6.589 ns/B | 1.19x |
| UCA sort key Swedish (reuse) | 5.487 ns/B | 7.246 ns/B | 1.32x |
| UCA sort key German phonebook | 5.761 ns/B | 9.924 ns/B | 1.72x |
| UCA sort key Chinese pinyin | 1.399 ns/B | 3.470 ns/B | 2.48x |
| UCA sort key mixed (utf16) | 5.146 ns/B | 6.589 ns/B | 1.28x |
| UCA sort key Swedish (utf16) | 5.204 ns/B | 7.246 ns/B | 1.39x |
| UCA sort key Chinese pinyin (utf16) | 1.410 ns/B | 3.470 ns/B | 2.46x |
| UCA compare mixed (assume valid) | 10.775 ns/op | 51.269 ns/op | 4.76x |
| UCA compare mixed early (assume valid) | 4.020 ns/op | 9.629 ns/op | 2.40x |
| UCA compare Swedish (assume valid) | 6.014 ns/op | 135.940 ns/op | 22.60x |
| UCA compare mixed (utf16) | 5.013 ns/op | 51.269 ns/op | 10.23x |
| UCA compare mixed early (utf16) | 2.758 ns/op | 9.629 ns/op | 3.49x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.817 ns/B | 1.079 ns/B | 1.32x |
| UTF-8 -> GBK Chinese | 0.797 ns/B | 1.243 ns/B | 1.56x |
| UTF-8 -> EUC-KR Korean | 0.752 ns/B | 1.237 ns/B | 1.64x |
| GBK -> UTF-8 Chinese | 1.344 ns/B | 2.431 ns/B | 1.81x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.372 ns/B | 3.07x |
| GBK -> UTF-16LE Chinese | 0.675 ns/B | 2.314 ns/B | 3.43x |
| UTF-8 -> UTF-32LE ASCII | 0.119 ns/B | 3.071 ns/B | 25.81x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.338 ns/B | 30.77x |
| UTF-16LE -> UTF-32LE ASCII | 0.181 ns/B | 0.525 ns/B | 2.90x |
| UTF-16LE -> UTF-32LE Chinese | 0.062 ns/B | 0.190 ns/B | 3.06x |
| UTF-32LE -> UTF-16LE ASCII | 0.228 ns/B | 0.587 ns/B | 2.57x |
| UTF-32LE -> UTF-16LE Chinese | 0.092 ns/B | 0.272 ns/B | 2.96x |
| windows-1252 -> UTF-8 accents | 0.646 ns/B | 1.172 ns/B | 1.81x |
| UTF-8 -> windows-1252 accents | 0.762 ns/B | 1.137 ns/B | 1.49x |
| IBM866 -> UTF-8 Russian | 0.512 ns/B | 1.098 ns/B | 2.14x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.355 ns/op | 5.996 ns/op | 16.89x |
| Script | 0.354 ns/op | 7.493 ns/op | 21.17x |
| Canonical_Combining_Class | 0.355 ns/op | 8.561 ns/op | 24.12x |
| UnicodeSet contains | 0.451 ns/op | 17.358 ns/op | 38.49x |
| UnicodeSet closeOver Alphabetic | 386.255 ns/op | 109086.735 ns/op | 282.42x |
| search word | 21.567 ns/op | 393.033 ns/op | 18.22x |
| search missing | 126.277 ns/op | 3284.347 ns/op | 26.01x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 8.721 ns/B | 182.781 ns/B | 20.96x |
| Greek-Latin-BGN | 12.110 ns/B | 78.904 ns/B | 6.52x |
| Katakana-Latin-BGN | 16.507 ns/B | 46.062 ns/B | 2.79x |
| Amharic-Latin-BGN | 10.089 ns/B | 28.553 ns/B | 2.83x |
| Russian-Latin-BGN | 14.006 ns/B | 48.670 ns/B | 3.47x |
| Ukrainian-Latin-BGN | 11.638 ns/B | 44.113 ns/B | 3.79x |
| Arabic shaping | 4.050 ns/B | 4.778 ns/B | 1.18x |
| Arabic shaping (utf16) | 3.624 ns/B | 4.778 ns/B | 1.32x |
| spoof bidi skeleton | 96.978 ns/op | 291.562 ns/op | 3.01x |
| idna toASCII | 206.177 ns/op | 333.714 ns/op | 1.62x |
| idna toUnicode | 129.730 ns/op | 191.296 ns/op | 1.47x |
| plural en | 10.461 ns/op | 42.763 ns/op | 4.09x |
| date full format | 62.637 ns/op | 1139.600 ns/op | 18.19x |
| char name | 18.510 ns/op | 54.031 ns/op | 2.92x |
| find by name | 124.182 ns/op | 37044.118 ns/op | 298.31x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows in the earlier profiles measure the
  convenience API and are not comparable to `unorm2_normalize`; where
  both were reported, the UTF-16 row is the fair one.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows. The UTF-8 rows are
  slower, so the same-contract margins are at least the listed values;
  the thinnest same-contract collation row is UCA sort key mixed
  (utf16) at 1.28x.
- The shaping table likewise lists the UTF-16 row (same contract as
  `u_shapeArabic`) and the UTF-8 convenience row; the same-contract
  Arabic shaping margin is 1.32x.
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
  those runs are checked sixteen units at a time. The jamo row uses the
  batched run composer in the UTF-16 fused scan, and the Georgian row
  uses the space-bridging run in `isNormalizedUtf16`.

## Validation

- Debug test step: 543 passed, two environment-gated skips (545 total).
- ReleaseSafe native: 545 passed.
- The thousand-case mixed-script differential test compares the UTF-16
  path against the codepoint path for all four forms and includes
  Georgian letters, U+10FC, the Hangul syllables and jamo, and the
  block edges. Explicit tests pin dakuten composition, Hangul runs with
  ASCII punctuation, trailing jamo T composition, marks after ASCII or
  a space, batched jamo bridges, the NFC block edges, and the
  vector-window boundary.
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
