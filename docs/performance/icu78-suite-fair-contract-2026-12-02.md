# ICU 78.3 fair-contract profile, 2026-12-02

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. `u_shapeArabic`
writes into a caller buffer, so the fair shaping row is
`shapeArabicUtf16Into`. The collation rows list both the UTF-16 rows
(same contract as `ucol_getSortKey`) and the UTF-8 convenience rows.
This profile re-runs the full suite after the collation, shaping, and
DBCS conversion work: the mixed UTF-16 sort key is now 1.77x, UTF-8 to
Shift_JIS is 1.87x, UTF-8 to GBK is 2.29x, and the NFC Japanese row is
7.50x. The thinnest same-contract rows are UCA sort key Swedish (reuse)
1.38x and Arabic shaping (utf16 into) 1.54x; the UTF-8 shaping rows
(1.19-1.22x) are convenience rows that include the UTF-8 encode and are
therefore conservative.

## Method

- Intel Core i9-13900K, logical CPU 4, Linux x86-64. icuz built with
  `zig build bench-build` (ReleaseFast), unstripped. ICU 78.3 is the
  conda-forge package `icu-78.3-h33c6efd_0` built with GCC 13
  `-O2 -std=c++17`.
- Five icuz rounds and three ICU rounds, alternating; every row
  reports the minimum across rounds. Both harnesses generate identical
  inputs and divide by the UTF-8 byte length.
- The ICU harness is unchanged (`bench/icu_bench.cpp` `6baac05f...`);
  the icuz harness hash is unchanged (`bench/bench.zig` `db485119...`).
  Host load averaged three to six during the pass.
- The shaping row is the noisiest; its focused harness spread 3.0-3.9
  ns/B while the ICU row stayed near 4.7-4.8.
- [Raw samples](icu78-suite-fair-contract-2026-12-02.json) record all
  rounds, harness hashes, output hashes, and the ICU package path.

## Results

Values are the minimum across rounds. Ratio is ICU divided by icuz, so
values above one mean icuz is faster.


### Normalization and case

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| NFC ASCII (utf16 reuse) | 0.083 ns/B | 0.493 ns/B | 5.94x |
| NFC mixed (utf16 reuse) | 0.860 ns/B | 1.381 ns/B | 1.61x |
| NFC Chinese (utf16 reuse) | 0.047 ns/B | 0.389 ns/B | 8.28x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.375 ns/B | 7.50x |
| NFC jamo (utf16 reuse) | 0.478 ns/B | 1.109 ns/B | 2.32x |
| NFC e+marks (utf16 reuse) | 4.446 ns/B | 8.940 ns/B | 2.01x |
| NFC Georgian (utf16 reuse) | 0.167 ns/B | 0.392 ns/B | 2.35x |
| NFC Hebrew (utf16 reuse) | 0.385 ns/B | 0.637 ns/B | 1.65x |
| NFC Arabic (utf16 reuse) | 0.210 ns/B | 0.555 ns/B | 2.64x |
| NFC Devanagari (utf16 reuse) | 0.205 ns/B | 0.508 ns/B | 2.48x |
| NFC Thai (utf16 reuse) | 0.242 ns/B | 0.499 ns/B | 2.06x |
| NFC Amharic (utf16 reuse) | 0.213 ns/B | 0.498 ns/B | 2.34x |
| NFC Korean (utf16 reuse) | 0.040 ns/B | 0.487 ns/B | 12.17x |
| isNormalized ASCII (utf16) | 0.047 ns/B | 0.400 ns/B | 8.51x |
| isNormalized mixed (utf16) | 0.317 ns/B | 0.813 ns/B | 2.56x |
| isNormalized Chinese (utf16) | 0.155 ns/B | 0.466 ns/B | 3.01x |
| isNormalized Georgian (utf16) | 0.153 ns/B | 0.341 ns/B | 2.23x |
| lower ASCII (utf16) | 0.109 ns/B | 0.894 ns/B | 8.20x |
| lower mixed (utf16) | 0.597 ns/B | 0.954 ns/B | 1.60x |
| case fold mixed (utf16) | 0.709 ns/B | 1.044 ns/B | 1.47x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.899 ns/B | 13.007 ns/B | 14.47x |
| grapheme mixed | 2.114 ns/B | 7.649 ns/B | 3.62x |
| word ASCII | 1.613 ns/B | 6.093 ns/B | 3.78x |
| word mixed | 4.027 ns/B | 8.530 ns/B | 2.12x |
| word Thai dictionary | 7.895 ns/B | 18.204 ns/B | 2.31x |
| word CJK dictionary | 14.363 ns/B | 39.294 ns/B | 2.74x |
| line break mixed | 2.560 ns/B | 3.575 ns/B | 1.40x |
| line break ASCII | 2.704 ns/B | 4.338 ns/B | 1.60x |
| line break Chinese | 2.391 ns/B | 4.732 ns/B | 1.98x |
| sentence mixed | 1.586 ns/B | 2.794 ns/B | 1.76x |
| sentence ASCII | 1.357 ns/B | 3.691 ns/B | 2.72x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.079 ns/B | 8.117 ns/B | 3.90x |
| UCA sort key mixed (reuse) | 3.947 ns/B | 6.419 ns/B | 1.63x |
| UCA sort key Swedish (reuse) | 5.246 ns/B | 7.253 ns/B | 1.38x |
| UCA sort key German phonebook | 5.716 ns/B | 9.787 ns/B | 1.71x |
| UCA sort key Chinese pinyin | 1.305 ns/B | 3.431 ns/B | 2.63x |
| UCA sort key mixed (utf16) | 3.630 ns/B | 6.419 ns/B | 1.77x |
| UCA sort key Swedish (utf16) | 4.558 ns/B | 7.253 ns/B | 1.59x |
| UCA sort key Chinese pinyin (utf16) | 1.071 ns/B | 3.431 ns/B | 3.20x |
| UCA compare mixed (assume valid) | 10.776 ns/op | 51.227 ns/op | 4.75x |
| UCA compare mixed early (assume valid) | 4.012 ns/op | 9.059 ns/op | 2.26x |
| UCA compare Swedish (assume valid) | 6.014 ns/op | 135.737 ns/op | 22.57x |
| UCA compare mixed (utf16) | 5.013 ns/op | 51.227 ns/op | 10.22x |
| UCA compare mixed early (utf16) | 2.758 ns/op | 9.059 ns/op | 3.28x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.574 ns/B | 1.075 ns/B | 1.87x |
| UTF-8 -> GBK Chinese | 0.533 ns/B | 1.222 ns/B | 2.29x |
| UTF-8 -> EUC-KR Korean | 0.759 ns/B | 1.228 ns/B | 1.62x |
| GBK -> UTF-8 Chinese | 1.327 ns/B | 2.435 ns/B | 1.83x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.371 ns/B | 3.07x |
| GBK -> UTF-16LE Chinese | 0.673 ns/B | 2.283 ns/B | 3.39x |
| UTF-8 -> UTF-32LE ASCII | 0.119 ns/B | 3.070 ns/B | 25.80x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.343 ns/B | 30.80x |
| UTF-16LE -> UTF-32LE ASCII | 0.181 ns/B | 0.525 ns/B | 2.90x |
| UTF-16LE -> UTF-32LE Chinese | 0.063 ns/B | 0.179 ns/B | 2.84x |
| UTF-32LE -> UTF-16LE ASCII | 0.241 ns/B | 0.588 ns/B | 2.44x |
| UTF-32LE -> UTF-16LE Chinese | 0.094 ns/B | 0.261 ns/B | 2.78x |
| windows-1252 -> UTF-8 accents | 0.698 ns/B | 1.174 ns/B | 1.68x |
| UTF-8 -> windows-1252 accents | 0.762 ns/B | 1.135 ns/B | 1.49x |
| IBM866 -> UTF-8 Russian | 0.539 ns/B | 1.098 ns/B | 2.04x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.355 ns/op | 5.998 ns/op | 16.90x |
| Script | 0.354 ns/op | 7.497 ns/op | 21.18x |
| Canonical_Combining_Class | 0.355 ns/op | 8.560 ns/op | 24.11x |
| UnicodeSet contains | 0.451 ns/op | 17.317 ns/op | 38.40x |
| UnicodeSet closeOver Alphabetic | 394.060 ns/op | 109313.077 ns/op | 277.40x |
| search word | 19.074 ns/op | 383.586 ns/op | 20.11x |
| search missing | 87.723 ns/op | 3297.863 ns/op | 37.59x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 9.306 ns/B | 182.291 ns/B | 19.59x |
| Greek-Latin-BGN | 11.952 ns/B | 78.826 ns/B | 6.60x |
| Katakana-Latin-BGN | 16.363 ns/B | 45.935 ns/B | 2.81x |
| Amharic-Latin-BGN | 9.394 ns/B | 28.438 ns/B | 3.03x |
| Russian-Latin-BGN | 13.748 ns/B | 48.641 ns/B | 3.54x |
| Ukrainian-Latin-BGN | 11.604 ns/B | 44.006 ns/B | 3.79x |
| Arabic shaping (utf16 into) | 3.072 ns/B | 4.735 ns/B | 1.54x |
| Arabic shaping (utf16) | 3.118 ns/B | 4.735 ns/B | 1.52x |
| Arabic shaping (into) | 3.984 ns/B | 4.735 ns/B | 1.19x |
| Arabic shaping | 3.878 ns/B | 4.735 ns/B | 1.22x |
| spoof bidi skeleton | 97.484 ns/op | 291.880 ns/op | 2.99x |
| idna toASCII | 204.397 ns/op | 332.622 ns/op | 1.63x |
| idna toUnicode | 129.575 ns/op | 191.203 ns/op | 1.48x |
| plural en | 10.332 ns/op | 44.086 ns/op | 4.27x |
| date full format | 62.361 ns/op | 1128.806 ns/op | 18.10x |
| char name | 18.709 ns/op | 54.861 ns/op | 2.93x |
| find by name | 125.119 ns/op | 37260.789 ns/op | 297.80x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows measure the convenience API and are
  not comparable to `unorm2_normalize`.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows; the UTF-8 rows are
  slower, so the same-contract margins are at least the listed values.
- The shaping rows list the caller-buffer entries (same contract as
  `u_shapeArabic`) and the allocating entries. Arabic shaping (utf16
  into) is 1.54x; the UTF-8 convenience rows are conservative.
- The segmentation, transliteration, and search rows compare icuz's
  UTF-8 API (its only API for those algorithms) with ICU's UTF-16 break
  iterator, transliterator, and search APIs. icuz performs the UTF-8
  decoding as part of the measured work, so those margins are
  conservative rather than inflated. Charset rows use byte contracts
  on both sides, and property rows use scalar contracts.
- The NFC Japanese, Chinese, and Korean wins come from the vectorized
  quick check; the jamo rows use the run composers, the Georgian row
  uses the space-bridging run in the normalized check, and the collation
  mixed rows use the vectorized UTF-16 decode, the complex-entry side
  table, and the fused level sinks.

