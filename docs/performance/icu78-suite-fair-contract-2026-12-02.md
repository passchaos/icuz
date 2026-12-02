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
DBCS conversion, and single-byte encoder work: the mixed UTF-16 sort key
is 1.70x, UTF-8 to Shift_JIS is 1.70x, UTF-8 to GBK is 2.32x, and the
NFC Japanese row is 7.50x. UTF-8 to windows-1252 accents moved from
1.52x to 1.81x with the C3 identity encoder; the thinnest same-contract
rows are now Arabic shaping (utf16 into) 1.52x, UCA sort key Swedish
(reuse) 1.53x, case fold mixed (utf16) 1.54x, and idna toUnicode 1.57x.
The UTF-8 shaping rows (1.21x) are convenience rows that include the
UTF-8 encode and are therefore conservative.

## Method

- Intel Core i9-13900K, logical CPU 4, Linux x86-64. icuz built with
  `zig build bench-build` (ReleaseFast), unstripped. ICU 78.3 is the
  conda-forge package `icu-78.3-h33c6efd_0` built with GCC 13
  `-O2 -std=c++17`.
- Five icuz rounds and three ICU rounds, alternating; every row
  reports the minimum across rounds. Both harnesses generate identical
  inputs and divide by the UTF-8 byte length.
- The ICU harness is unchanged (`bench/icu_bench.cpp` `6baac05f...`).
  Host load averaged five to seven during the pass.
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
| NFC ASCII (utf16 reuse) | 0.087 ns/B | 0.502 ns/B | 5.77x |
| NFC mixed (utf16 reuse) | 0.854 ns/B | 1.359 ns/B | 1.59x |
| NFC Chinese (utf16 reuse) | 0.047 ns/B | 0.390 ns/B | 8.30x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.375 ns/B | 7.50x |
| NFC jamo (utf16 reuse) | 0.524 ns/B | 1.103 ns/B | 2.10x |
| NFC e+marks (utf16 reuse) | 4.424 ns/B | 8.921 ns/B | 2.02x |
| NFC Georgian (utf16 reuse) | 0.166 ns/B | 0.393 ns/B | 2.37x |
| NFC Hebrew (utf16 reuse) | 0.387 ns/B | 0.621 ns/B | 1.60x |
| NFC Arabic (utf16 reuse) | 0.211 ns/B | 0.543 ns/B | 2.57x |
| NFC Devanagari (utf16 reuse) | 0.201 ns/B | 0.516 ns/B | 2.57x |
| NFC Thai (utf16 reuse) | 0.241 ns/B | 0.502 ns/B | 2.08x |
| NFC Amharic (utf16 reuse) | 0.273 ns/B | 0.491 ns/B | 1.80x |
| NFC Korean (utf16 reuse) | 0.040 ns/B | 0.492 ns/B | 12.30x |
| isNormalized ASCII (utf16) | 0.067 ns/B | 0.398 ns/B | 5.94x |
| isNormalized mixed (utf16) | 0.307 ns/B | 0.810 ns/B | 2.64x |
| isNormalized Chinese (utf16) | 0.162 ns/B | 0.463 ns/B | 2.86x |
| isNormalized Georgian (utf16) | 0.153 ns/B | 0.347 ns/B | 2.27x |
| lower ASCII (utf16) | 0.106 ns/B | 0.891 ns/B | 8.41x |
| lower mixed (utf16) | 0.599 ns/B | 0.949 ns/B | 1.58x |
| case fold mixed (utf16) | 0.663 ns/B | 1.018 ns/B | 1.54x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.887 ns/B | 12.665 ns/B | 14.28x |
| grapheme mixed | 2.109 ns/B | 7.648 ns/B | 3.63x |
| word ASCII | 1.640 ns/B | 6.255 ns/B | 3.81x |
| word mixed | 4.058 ns/B | 8.530 ns/B | 2.10x |
| word Thai dictionary | 7.840 ns/B | 18.385 ns/B | 2.35x |
| word CJK dictionary | 14.280 ns/B | 39.551 ns/B | 2.77x |
| line break mixed | 2.578 ns/B | 3.569 ns/B | 1.38x |
| line break ASCII | 2.707 ns/B | 4.351 ns/B | 1.61x |
| line break Chinese | 2.389 ns/B | 4.768 ns/B | 2.00x |
| sentence mixed | 1.585 ns/B | 2.799 ns/B | 1.77x |
| sentence ASCII | 1.370 ns/B | 3.668 ns/B | 2.68x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.159 ns/B | 8.168 ns/B | 3.78x |
| UCA sort key mixed (reuse) | 4.006 ns/B | 6.553 ns/B | 1.64x |
| UCA sort key Swedish (reuse) | 4.754 ns/B | 7.288 ns/B | 1.53x |
| UCA sort key German phonebook | 5.517 ns/B | 9.869 ns/B | 1.79x |
| UCA sort key Chinese pinyin | 1.335 ns/B | 3.411 ns/B | 2.56x |
| UCA sort key mixed (utf16) | 3.854 ns/B | 6.553 ns/B | 1.70x |
| UCA sort key Swedish (utf16) | 4.262 ns/B | 7.288 ns/B | 1.71x |
| UCA sort key Chinese pinyin (utf16) | 1.093 ns/B | 3.411 ns/B | 3.12x |
| UCA compare mixed (assume valid) | 10.059 ns/op | 50.069 ns/op | 4.98x |
| UCA compare mixed early (assume valid) | 4.009 ns/op | 9.041 ns/op | 2.26x |
| UCA compare Swedish (assume valid) | 6.013 ns/op | 135.556 ns/op | 22.54x |
| UCA compare mixed (utf16) | 5.012 ns/op | 50.069 ns/op | 9.99x |
| UCA compare mixed early (utf16) | 3.007 ns/op | 9.041 ns/op | 3.01x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.633 ns/B | 1.074 ns/B | 1.70x |
| UTF-8 -> GBK Chinese | 0.531 ns/B | 1.234 ns/B | 2.32x |
| UTF-8 -> EUC-KR Korean | 0.756 ns/B | 1.244 ns/B | 1.65x |
| GBK -> UTF-8 Chinese | 1.331 ns/B | 2.444 ns/B | 1.84x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.372 ns/B | 3.07x |
| GBK -> UTF-16LE Chinese | 0.671 ns/B | 2.289 ns/B | 3.41x |
| UTF-8 -> UTF-32LE ASCII | 0.118 ns/B | 3.066 ns/B | 25.98x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.330 ns/B | 30.71x |
| UTF-16LE -> UTF-32LE ASCII | 0.184 ns/B | 0.527 ns/B | 2.86x |
| UTF-16LE -> UTF-32LE Chinese | 0.074 ns/B | 0.181 ns/B | 2.45x |
| UTF-32LE -> UTF-16LE ASCII | 0.240 ns/B | 0.588 ns/B | 2.45x |
| UTF-32LE -> UTF-16LE Chinese | 0.088 ns/B | 0.271 ns/B | 3.08x |
| windows-1252 -> UTF-8 accents | 0.656 ns/B | 1.173 ns/B | 1.79x |
| UTF-8 -> windows-1252 accents | 0.628 ns/B | 1.138 ns/B | 1.81x |
| IBM866 -> UTF-8 Russian | 0.556 ns/B | 1.099 ns/B | 1.98x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.355 ns/op | 6.021 ns/op | 16.96x |
| Script | 0.354 ns/op | 7.548 ns/op | 21.32x |
| Canonical_Combining_Class | 0.355 ns/op | 8.600 ns/op | 24.23x |
| UnicodeSet contains | 0.451 ns/op | 17.434 ns/op | 38.66x |
| UnicodeSet closeOver Alphabetic | 389.465 ns/op | 109534.355 ns/op | 281.24x |
| search word | 19.928 ns/op | 388.939 ns/op | 19.52x |
| search missing | 87.704 ns/op | 3292.356 ns/op | 37.54x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 9.285 ns/B | 182.567 ns/B | 19.66x |
| Greek-Latin-BGN | 11.903 ns/B | 79.006 ns/B | 6.64x |
| Katakana-Latin-BGN | 16.442 ns/B | 45.944 ns/B | 2.79x |
| Amharic-Latin-BGN | 9.419 ns/B | 28.538 ns/B | 3.03x |
| Russian-Latin-BGN | 14.133 ns/B | 48.520 ns/B | 3.43x |
| Ukrainian-Latin-BGN | 11.430 ns/B | 44.192 ns/B | 3.87x |
| Arabic shaping (utf16 into) | 3.112 ns/B | 4.720 ns/B | 1.52x |
| Arabic shaping (utf16) | 3.166 ns/B | 4.720 ns/B | 1.49x |
| Arabic shaping (into) | 3.867 ns/B | 4.720 ns/B | 1.22x |
| Arabic shaping | 3.905 ns/B | 4.720 ns/B | 1.21x |
| spoof bidi skeleton | 96.940 ns/op | 292.472 ns/op | 3.02x |
| idna toASCII (into) | 202.239 ns/op | 332.596 ns/op | 1.64x |
| idna toUnicode (into) | 122.752 ns/op | 192.866 ns/op | 1.57x |
| plural en | 10.310 ns/op | 42.779 ns/op | 4.15x |
| date full format | 62.152 ns/op | 1141.692 ns/op | 18.37x |
| char name | 18.511 ns/op | 55.673 ns/op | 3.01x |
| find by name | 124.143 ns/op | 37325.144 ns/op | 300.66x |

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

