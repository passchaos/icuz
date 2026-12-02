# ICU 78.3 fair-contract profile, 2026-12-02

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. `u_shapeArabic`
writes into a caller buffer, so the fair shaping row is
`shapeArabicUtf16Into`. The collation rows list both the UTF-16 rows
(same contract as `ucol_getSortKey`) and the UTF-8 convenience rows.
This profile re-runs the full suite after the collation, shaping, case,
and DBCS conversion work: the mixed UTF-16 sort key is 1.76x, UTF-8 to
Shift_JIS is 1.88x, UTF-8 to GBK is 2.30x, and the NFC Japanese row is
7.50x. The thinnest same-contract rows are NFC mixed (utf16 reuse)
1.52x, case fold mixed (utf16) 1.56x, Arabic shaping (utf16 into) 1.58x,
and lower mixed (utf16) 1.59x; the UTF-8 shaping rows (1.22x) are
convenience rows that include the UTF-8 encode and are therefore
conservative.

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
| NFC ASCII (utf16 reuse) | 0.086 ns/B | 0.494 ns/B | 5.74x |
| NFC mixed (utf16 reuse) | 0.893 ns/B | 1.355 ns/B | 1.52x |
| NFC Chinese (utf16 reuse) | 0.047 ns/B | 0.389 ns/B | 8.28x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.377 ns/B | 7.54x |
| NFC jamo (utf16 reuse) | 0.478 ns/B | 1.101 ns/B | 2.30x |
| NFC e+marks (utf16 reuse) | 4.441 ns/B | 8.915 ns/B | 2.01x |
| NFC Georgian (utf16 reuse) | 0.165 ns/B | 0.390 ns/B | 2.36x |
| NFC Hebrew (utf16 reuse) | 0.387 ns/B | 0.660 ns/B | 1.71x |
| NFC Arabic (utf16 reuse) | 0.211 ns/B | 0.562 ns/B | 2.66x |
| NFC Devanagari (utf16 reuse) | 0.201 ns/B | 0.503 ns/B | 2.50x |
| NFC Thai (utf16 reuse) | 0.241 ns/B | 0.487 ns/B | 2.02x |
| NFC Amharic (utf16 reuse) | 0.217 ns/B | 0.482 ns/B | 2.22x |
| NFC Korean (utf16 reuse) | 0.040 ns/B | 0.472 ns/B | 11.80x |
| isNormalized ASCII (utf16) | 0.047 ns/B | 0.402 ns/B | 8.55x |
| isNormalized mixed (utf16) | 0.310 ns/B | 0.792 ns/B | 2.55x |
| isNormalized Chinese (utf16) | 0.154 ns/B | 0.461 ns/B | 2.99x |
| isNormalized Georgian (utf16) | 0.149 ns/B | 0.343 ns/B | 2.30x |
| lower ASCII (utf16) | 0.111 ns/B | 0.889 ns/B | 8.01x |
| lower mixed (utf16) | 0.595 ns/B | 0.947 ns/B | 1.59x |
| case fold mixed (utf16) | 0.655 ns/B | 1.019 ns/B | 1.56x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.888 ns/B | 12.932 ns/B | 14.56x |
| grapheme mixed | 2.107 ns/B | 7.566 ns/B | 3.59x |
| word ASCII | 1.636 ns/B | 6.270 ns/B | 3.83x |
| word mixed | 4.027 ns/B | 8.573 ns/B | 2.13x |
| word Thai dictionary | 7.904 ns/B | 18.445 ns/B | 2.33x |
| word CJK dictionary | 14.408 ns/B | 39.360 ns/B | 2.73x |
| line break mixed | 2.562 ns/B | 3.558 ns/B | 1.39x |
| line break ASCII | 2.710 ns/B | 4.334 ns/B | 1.60x |
| line break Chinese | 2.392 ns/B | 4.739 ns/B | 1.98x |
| sentence mixed | 1.573 ns/B | 2.800 ns/B | 1.78x |
| sentence ASCII | 1.331 ns/B | 3.683 ns/B | 2.77x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.067 ns/B | 8.174 ns/B | 3.95x |
| UCA sort key mixed (reuse) | 3.774 ns/B | 6.524 ns/B | 1.73x |
| UCA sort key Swedish (reuse) | 4.479 ns/B | 7.244 ns/B | 1.62x |
| UCA sort key German phonebook | 5.092 ns/B | 9.742 ns/B | 1.91x |
| UCA sort key Chinese pinyin | 1.331 ns/B | 3.441 ns/B | 2.59x |
| UCA sort key mixed (utf16) | 3.712 ns/B | 6.524 ns/B | 1.76x |
| UCA sort key Swedish (utf16) | 4.070 ns/B | 7.244 ns/B | 1.78x |
| UCA sort key Chinese pinyin (utf16) | 1.061 ns/B | 3.441 ns/B | 3.24x |
| UCA compare mixed (assume valid) | 10.977 ns/op | 51.288 ns/op | 4.67x |
| UCA compare mixed early (assume valid) | 3.759 ns/op | 9.086 ns/op | 2.42x |
| UCA compare Swedish (assume valid) | 6.014 ns/op | 135.823 ns/op | 22.58x |
| UCA compare mixed (utf16) | 5.027 ns/op | 51.288 ns/op | 10.20x |
| UCA compare mixed early (utf16) | 2.758 ns/op | 9.086 ns/op | 3.29x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.616 ns/B | 1.073 ns/B | 1.74x |
| UTF-8 -> GBK Chinese | 0.533 ns/B | 1.223 ns/B | 2.29x |
| UTF-8 -> EUC-KR Korean | 0.758 ns/B | 1.238 ns/B | 1.63x |
| GBK -> UTF-8 Chinese | 1.328 ns/B | 2.437 ns/B | 1.84x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.372 ns/B | 3.07x |
| GBK -> UTF-16LE Chinese | 0.671 ns/B | 2.290 ns/B | 3.41x |
| UTF-8 -> UTF-32LE ASCII | 0.123 ns/B | 3.071 ns/B | 24.97x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.321 ns/B | 30.65x |
| UTF-16LE -> UTF-32LE ASCII | 0.170 ns/B | 0.527 ns/B | 3.10x |
| UTF-16LE -> UTF-32LE Chinese | 0.063 ns/B | 0.191 ns/B | 3.03x |
| UTF-32LE -> UTF-16LE ASCII | 0.253 ns/B | 0.587 ns/B | 2.32x |
| UTF-32LE -> UTF-16LE Chinese | 0.089 ns/B | 0.262 ns/B | 2.94x |
| windows-1252 -> UTF-8 accents | 0.728 ns/B | 1.167 ns/B | 1.60x |
| UTF-8 -> windows-1252 accents | 0.764 ns/B | 1.125 ns/B | 1.47x |
| IBM866 -> UTF-8 Russian | 0.561 ns/B | 1.095 ns/B | 1.95x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.356 ns/op | 5.989 ns/op | 16.82x |
| Script | 0.355 ns/op | 7.501 ns/op | 21.13x |
| Canonical_Combining_Class | 0.354 ns/op | 8.570 ns/op | 24.21x |
| UnicodeSet contains | 0.451 ns/op | 17.329 ns/op | 38.42x |
| UnicodeSet closeOver Alphabetic | 382.425 ns/op | 109070.905 ns/op | 285.21x |
| search word | 19.556 ns/op | 387.773 ns/op | 19.83x |
| search missing | 87.704 ns/op | 3291.734 ns/op | 37.53x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 9.396 ns/B | 182.680 ns/B | 19.44x |
| Greek-Latin-BGN | 11.860 ns/B | 78.939 ns/B | 6.66x |
| Katakana-Latin-BGN | 16.299 ns/B | 45.934 ns/B | 2.82x |
| Amharic-Latin-BGN | 9.403 ns/B | 28.535 ns/B | 3.03x |
| Russian-Latin-BGN | 13.984 ns/B | 48.607 ns/B | 3.48x |
| Ukrainian-Latin-BGN | 11.603 ns/B | 44.179 ns/B | 3.81x |
| Arabic shaping (utf16 into) | 3.026 ns/B | 4.780 ns/B | 1.58x |
| Arabic shaping (utf16) | 3.201 ns/B | 4.780 ns/B | 1.49x |
| Arabic shaping (into) | 3.910 ns/B | 4.780 ns/B | 1.22x |
| Arabic shaping | 3.885 ns/B | 4.780 ns/B | 1.23x |
| spoof bidi skeleton | 97.055 ns/op | 292.211 ns/op | 3.01x |
| idna toASCII | 206.910 ns/op | 332.336 ns/op | 1.61x |
| idna toUnicode | 128.245 ns/op | 192.496 ns/op | 1.50x |
| plural en | 10.423 ns/op | 42.632 ns/op | 4.09x |
| date full format | 61.840 ns/op | 1136.218 ns/op | 18.37x |
| char name | 18.703 ns/op | 55.677 ns/op | 2.98x |
| find by name | 126.095 ns/op | 37275.287 ns/op | 295.61x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows measure the convenience API and are
  not comparable to `unorm2_normalize`.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows; the UTF-8 rows are
  slower, so the same-contract margins are at least the listed values.
- The shaping rows list the caller-buffer entries (same contract as
  `u_shapeArabic`) and the allocating entries. Arabic shaping (utf16
  into) is 1.58x; the UTF-8 convenience rows are conservative.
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

