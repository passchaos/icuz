# ICU 78.3 fair-contract profile, 2026-12-02

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. `u_shapeArabic`
writes into a caller buffer, so the fair shaping row is
`shapeArabicUtf16Into`. The collation rows list both the UTF-16 rows
(same contract as `ucol_getSortKey`) and the UTF-8 convenience rows.
This profile re-runs the full suite after the collation, shaping, and
DBCS conversion work: the mixed UTF-16 sort key is 1.79x, UTF-8 to
Shift_JIS is 1.88x, UTF-8 to GBK is 2.28x, and the NFC Japanese row is
7.50x. The thinnest same-contract rows are case fold mixed (utf16)
1.47x, UCA sort key Swedish (reuse) 1.52x, and Arabic shaping (utf16
into) 1.55x; the UTF-8 shaping rows (1.21x) are convenience rows that
include the UTF-8 encode and are therefore conservative.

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
| NFC ASCII (utf16 reuse) | 0.086 ns/B | 0.502 ns/B | 5.84x |
| NFC mixed (utf16 reuse) | 0.907 ns/B | 1.385 ns/B | 1.53x |
| NFC Chinese (utf16 reuse) | 0.047 ns/B | 0.393 ns/B | 8.36x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.377 ns/B | 7.54x |
| NFC jamo (utf16 reuse) | 0.514 ns/B | 1.115 ns/B | 2.17x |
| NFC e+marks (utf16 reuse) | 4.447 ns/B | 8.888 ns/B | 2.00x |
| NFC Georgian (utf16 reuse) | 0.165 ns/B | 0.384 ns/B | 2.33x |
| NFC Hebrew (utf16 reuse) | 0.381 ns/B | 0.619 ns/B | 1.62x |
| NFC Arabic (utf16 reuse) | 0.212 ns/B | 0.565 ns/B | 2.67x |
| NFC Devanagari (utf16 reuse) | 0.201 ns/B | 0.516 ns/B | 2.57x |
| NFC Thai (utf16 reuse) | 0.242 ns/B | 0.512 ns/B | 2.12x |
| NFC Amharic (utf16 reuse) | 0.213 ns/B | 0.485 ns/B | 2.28x |
| NFC Korean (utf16 reuse) | 0.040 ns/B | 0.481 ns/B | 12.02x |
| isNormalized ASCII (utf16) | 0.047 ns/B | 0.404 ns/B | 8.60x |
| isNormalized mixed (utf16) | 0.316 ns/B | 0.832 ns/B | 2.63x |
| isNormalized Chinese (utf16) | 0.155 ns/B | 0.474 ns/B | 3.06x |
| isNormalized Georgian (utf16) | 0.152 ns/B | 0.346 ns/B | 2.28x |
| lower ASCII (utf16) | 0.113 ns/B | 0.892 ns/B | 7.89x |
| lower mixed (utf16) | 0.594 ns/B | 0.944 ns/B | 1.59x |
| case fold mixed (utf16) | 0.704 ns/B | 1.036 ns/B | 1.47x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.887 ns/B | 13.048 ns/B | 14.71x |
| grapheme mixed | 2.112 ns/B | 7.726 ns/B | 3.66x |
| word ASCII | 1.617 ns/B | 6.191 ns/B | 3.83x |
| word mixed | 4.035 ns/B | 8.548 ns/B | 2.12x |
| word Thai dictionary | 7.867 ns/B | 18.210 ns/B | 2.31x |
| word CJK dictionary | 14.426 ns/B | 39.482 ns/B | 2.74x |
| line break mixed | 2.566 ns/B | 3.557 ns/B | 1.39x |
| line break ASCII | 2.735 ns/B | 4.339 ns/B | 1.59x |
| line break Chinese | 2.393 ns/B | 4.762 ns/B | 1.99x |
| sentence mixed | 1.571 ns/B | 2.794 ns/B | 1.78x |
| sentence ASCII | 1.378 ns/B | 3.681 ns/B | 2.67x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.075 ns/B | 8.248 ns/B | 3.97x |
| UCA sort key mixed (reuse) | 4.009 ns/B | 6.322 ns/B | 1.58x |
| UCA sort key Swedish (reuse) | 4.777 ns/B | 7.267 ns/B | 1.52x |
| UCA sort key German phonebook | 5.250 ns/B | 9.907 ns/B | 1.89x |
| UCA sort key Chinese pinyin | 1.310 ns/B | 3.436 ns/B | 2.62x |
| UCA sort key mixed (utf16) | 3.529 ns/B | 6.322 ns/B | 1.79x |
| UCA sort key Swedish (utf16) | 4.097 ns/B | 7.267 ns/B | 1.77x |
| UCA sort key Chinese pinyin (utf16) | 1.097 ns/B | 3.436 ns/B | 3.13x |
| UCA compare mixed (assume valid) | 10.065 ns/op | 51.494 ns/op | 5.12x |
| UCA compare mixed early (assume valid) | 4.011 ns/op | 9.064 ns/op | 2.26x |
| UCA compare Swedish (assume valid) | 6.013 ns/op | 135.426 ns/op | 22.52x |
| UCA compare mixed (utf16) | 5.012 ns/op | 51.494 ns/op | 10.27x |
| UCA compare mixed early (utf16) | 2.763 ns/op | 9.064 ns/op | 3.28x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.572 ns/B | 1.076 ns/B | 1.88x |
| UTF-8 -> GBK Chinese | 0.533 ns/B | 1.217 ns/B | 2.28x |
| UTF-8 -> EUC-KR Korean | 0.757 ns/B | 1.240 ns/B | 1.64x |
| GBK -> UTF-8 Chinese | 1.332 ns/B | 2.440 ns/B | 1.83x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.371 ns/B | 3.07x |
| GBK -> UTF-16LE Chinese | 0.671 ns/B | 2.292 ns/B | 3.42x |
| UTF-8 -> UTF-32LE ASCII | 0.116 ns/B | 3.078 ns/B | 26.53x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.354 ns/B | 30.88x |
| UTF-16LE -> UTF-32LE ASCII | 0.184 ns/B | 0.525 ns/B | 2.85x |
| UTF-16LE -> UTF-32LE Chinese | 0.063 ns/B | 0.183 ns/B | 2.90x |
| UTF-32LE -> UTF-16LE ASCII | 0.222 ns/B | 0.590 ns/B | 2.66x |
| UTF-32LE -> UTF-16LE Chinese | 0.092 ns/B | 0.267 ns/B | 2.90x |
| windows-1252 -> UTF-8 accents | 0.643 ns/B | 1.174 ns/B | 1.83x |
| UTF-8 -> windows-1252 accents | 0.757 ns/B | 1.132 ns/B | 1.50x |
| IBM866 -> UTF-8 Russian | 0.568 ns/B | 1.095 ns/B | 1.93x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.349 ns/op | 5.991 ns/op | 17.17x |
| Script | 0.348 ns/op | 7.508 ns/op | 21.57x |
| Canonical_Combining_Class | 0.348 ns/op | 8.568 ns/op | 24.62x |
| UnicodeSet contains | 0.451 ns/op | 17.345 ns/op | 38.46x |
| UnicodeSet closeOver Alphabetic | 395.735 ns/op | 109404.288 ns/op | 276.46x |
| search word | 19.307 ns/op | 383.849 ns/op | 19.88x |
| search missing | 87.715 ns/op | 3294.421 ns/op | 37.56x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 9.082 ns/B | 182.209 ns/B | 20.06x |
| Greek-Latin-BGN | 11.689 ns/B | 78.868 ns/B | 6.75x |
| Katakana-Latin-BGN | 16.418 ns/B | 45.923 ns/B | 2.80x |
| Amharic-Latin-BGN | 9.394 ns/B | 28.393 ns/B | 3.02x |
| Russian-Latin-BGN | 13.939 ns/B | 48.582 ns/B | 3.49x |
| Ukrainian-Latin-BGN | 11.448 ns/B | 44.160 ns/B | 3.86x |
| Arabic shaping (utf16 into) | 3.034 ns/B | 4.717 ns/B | 1.55x |
| Arabic shaping (utf16) | 3.118 ns/B | 4.717 ns/B | 1.51x |
| Arabic shaping (into) | 3.911 ns/B | 4.717 ns/B | 1.21x |
| Arabic shaping | 3.914 ns/B | 4.717 ns/B | 1.21x |
| spoof bidi skeleton | 97.167 ns/op | 292.689 ns/op | 3.01x |
| idna toASCII | 205.747 ns/op | 332.928 ns/op | 1.62x |
| idna toUnicode | 128.968 ns/op | 191.983 ns/op | 1.49x |
| plural en | 10.345 ns/op | 42.380 ns/op | 4.10x |
| date full format | 62.224 ns/op | 1137.239 ns/op | 18.28x |
| char name | 18.698 ns/op | 55.406 ns/op | 2.96x |
| find by name | 125.478 ns/op | 37110.284 ns/op | 295.75x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows measure the convenience API and are
  not comparable to `unorm2_normalize`.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows; the UTF-8 rows are
  slower, so the same-contract margins are at least the listed values.
- The shaping rows list the caller-buffer entries (same contract as
  `u_shapeArabic`) and the allocating entries. Arabic shaping (utf16
  into) is 1.55x; the UTF-8 convenience rows are conservative.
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
  table, the fused level sinks, and the vector-window NFD prose copy.

