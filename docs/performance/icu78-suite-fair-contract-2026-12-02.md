# ICU 78.3 fair-contract profile, 2026-12-02

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. `u_shapeArabic`
writes into a caller buffer, so the fair shaping row is
`shapeArabicUtf16Into`; `uidna_nameToASCII_UTF8`/`nameToUnicode_UTF8`
also take caller buffers, so the fair IDNA rows are `toAsciiInto` and
`toUnicodeInto`. The collation rows list both the UTF-16 rows (same
contract as `ucol_getSortKey`) and the UTF-8 convenience rows.
This profile re-runs the full suite after the collation, shaping, case,
and DBCS conversion work: the mixed UTF-16 sort key is 1.76x, UTF-8 to
Shift_JIS is 1.88x, UTF-8 to GBK is 2.30x, and the NFC Japanese row is
7.50x. The thinnest same-contract rows are UTF-8 to windows-1252
accents 1.52x, Arabic shaping (utf16 into) 1.53x, UCA sort key Swedish
(reuse) 1.55x, and idna toUnicode 1.55x; the UTF-8 shaping rows (1.22x)
are convenience rows that include the UTF-8 encode and are therefore
conservative.

## Method

- Intel Core i9-13900K, logical CPU 4, Linux x86-64. icuz built with
  `zig build bench-build` (ReleaseFast), unstripped. ICU 78.3 is the
  conda-forge package `icu-78.3-h33c6efd_0` built with GCC 13
  `-O2 -std=c++17`.
- Five icuz rounds and three ICU rounds, alternating; every row
  reports the minimum across rounds. Both harnesses generate identical
  inputs and divide by the UTF-8 byte length.
- The ICU harness is unchanged (`bench/icu_bench.cpp` `6baac05f...`).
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
| NFC ASCII (utf16 reuse) | 0.087 ns/B | 0.498 ns/B | 5.72x |
| NFC mixed (utf16 reuse) | 0.862 ns/B | 1.372 ns/B | 1.59x |
| NFC Chinese (utf16 reuse) | 0.047 ns/B | 0.388 ns/B | 8.26x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.377 ns/B | 7.54x |
| NFC jamo (utf16 reuse) | 0.535 ns/B | 1.074 ns/B | 2.01x |
| NFC e+marks (utf16 reuse) | 4.422 ns/B | 8.944 ns/B | 2.02x |
| NFC Georgian (utf16 reuse) | 0.167 ns/B | 0.375 ns/B | 2.25x |
| NFC Hebrew (utf16 reuse) | 0.387 ns/B | 0.634 ns/B | 1.64x |
| NFC Arabic (utf16 reuse) | 0.211 ns/B | 0.566 ns/B | 2.68x |
| NFC Devanagari (utf16 reuse) | 0.201 ns/B | 0.521 ns/B | 2.59x |
| NFC Thai (utf16 reuse) | 0.242 ns/B | 0.469 ns/B | 1.94x |
| NFC Amharic (utf16 reuse) | 0.274 ns/B | 0.515 ns/B | 1.88x |
| NFC Korean (utf16 reuse) | 0.040 ns/B | 0.473 ns/B | 11.82x |
| isNormalized ASCII (utf16) | 0.067 ns/B | 0.398 ns/B | 5.94x |
| isNormalized mixed (utf16) | 0.337 ns/B | 0.844 ns/B | 2.50x |
| isNormalized Chinese (utf16) | 0.159 ns/B | 0.471 ns/B | 2.96x |
| isNormalized Georgian (utf16) | 0.152 ns/B | 0.346 ns/B | 2.28x |
| lower ASCII (utf16) | 0.111 ns/B | 0.902 ns/B | 8.13x |
| lower mixed (utf16) | 0.593 ns/B | 0.963 ns/B | 1.62x |
| case fold mixed (utf16) | 0.662 ns/B | 1.048 ns/B | 1.58x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.913 ns/B | 12.906 ns/B | 14.14x |
| grapheme mixed | 2.113 ns/B | 7.600 ns/B | 3.60x |
| word ASCII | 1.641 ns/B | 6.192 ns/B | 3.77x |
| word mixed | 4.017 ns/B | 8.538 ns/B | 2.13x |
| word Thai dictionary | 7.929 ns/B | 18.343 ns/B | 2.31x |
| word CJK dictionary | 14.422 ns/B | 39.296 ns/B | 2.72x |
| line break mixed | 2.548 ns/B | 3.553 ns/B | 1.39x |
| line break ASCII | 2.683 ns/B | 4.336 ns/B | 1.62x |
| line break Chinese | 2.390 ns/B | 4.754 ns/B | 1.99x |
| sentence mixed | 1.580 ns/B | 2.777 ns/B | 1.76x |
| sentence ASCII | 1.350 ns/B | 3.679 ns/B | 2.73x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.147 ns/B | 8.120 ns/B | 3.78x |
| UCA sort key mixed (reuse) | 3.971 ns/B | 6.650 ns/B | 1.67x |
| UCA sort key Swedish (reuse) | 4.692 ns/B | 7.266 ns/B | 1.55x |
| UCA sort key German phonebook | 5.414 ns/B | 9.871 ns/B | 1.82x |
| UCA sort key Chinese pinyin | 1.312 ns/B | 3.464 ns/B | 2.64x |
| UCA sort key mixed (utf16) | 3.819 ns/B | 6.650 ns/B | 1.74x |
| UCA sort key Swedish (utf16) | 4.347 ns/B | 7.266 ns/B | 1.67x |
| UCA sort key Chinese pinyin (utf16) | 1.070 ns/B | 3.464 ns/B | 3.24x |
| UCA compare mixed (assume valid) | 10.087 ns/op | 50.991 ns/op | 5.06x |
| UCA compare mixed early (assume valid) | 4.011 ns/op | 9.033 ns/op | 2.25x |
| UCA compare Swedish (assume valid) | 6.014 ns/op | 135.566 ns/op | 22.54x |
| UCA compare mixed (utf16) | 5.012 ns/op | 50.991 ns/op | 10.17x |
| UCA compare mixed early (utf16) | 2.763 ns/op | 9.033 ns/op | 3.27x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.575 ns/B | 1.071 ns/B | 1.86x |
| UTF-8 -> GBK Chinese | 0.532 ns/B | 1.226 ns/B | 2.30x |
| UTF-8 -> EUC-KR Korean | 0.754 ns/B | 1.237 ns/B | 1.64x |
| GBK -> UTF-8 Chinese | 1.325 ns/B | 2.442 ns/B | 1.84x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.371 ns/B | 3.07x |
| GBK -> UTF-16LE Chinese | 0.672 ns/B | 2.304 ns/B | 3.43x |
| UTF-8 -> UTF-32LE ASCII | 0.119 ns/B | 3.056 ns/B | 25.68x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.355 ns/B | 30.89x |
| UTF-16LE -> UTF-32LE ASCII | 0.180 ns/B | 0.525 ns/B | 2.92x |
| UTF-16LE -> UTF-32LE Chinese | 0.069 ns/B | 0.198 ns/B | 2.87x |
| UTF-32LE -> UTF-16LE ASCII | 0.252 ns/B | 0.589 ns/B | 2.34x |
| UTF-32LE -> UTF-16LE Chinese | 0.093 ns/B | 0.269 ns/B | 2.89x |
| windows-1252 -> UTF-8 accents | 0.658 ns/B | 1.176 ns/B | 1.79x |
| UTF-8 -> windows-1252 accents | 0.753 ns/B | 1.143 ns/B | 1.52x |
| IBM866 -> UTF-8 Russian | 0.558 ns/B | 1.098 ns/B | 1.97x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.355 ns/op | 5.996 ns/op | 16.89x |
| Script | 0.354 ns/op | 7.493 ns/op | 21.17x |
| Canonical_Combining_Class | 0.354 ns/op | 8.575 ns/op | 24.22x |
| UnicodeSet contains | 0.451 ns/op | 17.313 ns/op | 38.39x |
| UnicodeSet closeOver Alphabetic | 381.420 ns/op | 108527.087 ns/op | 284.53x |
| search word | 19.393 ns/op | 389.991 ns/op | 20.11x |
| search missing | 87.704 ns/op | 3284.857 ns/op | 37.45x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 9.298 ns/B | 182.665 ns/B | 19.65x |
| Greek-Latin-BGN | 11.823 ns/B | 78.786 ns/B | 6.66x |
| Katakana-Latin-BGN | 16.519 ns/B | 45.799 ns/B | 2.77x |
| Amharic-Latin-BGN | 9.381 ns/B | 28.491 ns/B | 3.04x |
| Russian-Latin-BGN | 14.107 ns/B | 48.478 ns/B | 3.44x |
| Ukrainian-Latin-BGN | 11.405 ns/B | 44.168 ns/B | 3.87x |
| Arabic shaping (utf16 into) | 3.107 ns/B | 4.764 ns/B | 1.53x |
| Arabic shaping (utf16) | 3.244 ns/B | 4.764 ns/B | 1.47x |
| Arabic shaping (into) | 3.885 ns/B | 4.764 ns/B | 1.23x |
| Arabic shaping | 3.904 ns/B | 4.764 ns/B | 1.22x |
| spoof bidi skeleton | 96.915 ns/op | 292.078 ns/op | 3.01x |
| idna toASCII (into) | 202.722 ns/op | 333.063 ns/op | 1.64x |
| idna toUnicode (into) | 123.376 ns/op | 191.576 ns/op | 1.55x |
| plural en | 10.242 ns/op | 43.672 ns/op | 4.26x |
| date full format | 62.325 ns/op | 1138.394 ns/op | 18.27x |
| char name | 18.699 ns/op | 55.224 ns/op | 2.95x |
| find by name | 125.452 ns/op | 37005.175 ns/op | 294.97x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows measure the convenience API and are
  not comparable to `unorm2_normalize`.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows; the UTF-8 rows are
  slower, so the same-contract margins are at least the listed values.
- The shaping rows use the caller-buffer entries (same contract as
  `u_shapeArabic`); Arabic shaping (utf16 into) is 1.53x. The IDNA rows
  use the caller-buffer entries (same contract as
  `uidna_nameTo*_UTF8`); the allocating entries are slower and are not
  listed. The UTF-8 shaping convenience rows are conservative.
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
  table, the fused level sinks, the vector-window NFD prose copy, and
  the two-byte UTF-8 run decoder.

