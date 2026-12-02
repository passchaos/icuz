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
DBCS conversion, single-byte encoder, and module-structure work: the
mixed UTF-16 sort key is 1.63x, UTF-8 to Shift_JIS is 1.72x, UTF-8 to
GBK is 2.31x, and the NFC Japanese row is 7.50x. UTF-8 to windows-1252
accents is 1.82x with the C3 identity encoder; the thinnest
same-contract rows are Arabic shaping (utf16 into) 1.53x, case fold
mixed (utf16) 1.56x, UCA sort key Swedish (reuse) 1.56x, and idna
toUnicode 1.57x. The UTF-8 shaping rows (1.19-1.21x) are convenience
rows that include the UTF-8 encode and are therefore conservative.

## Method

- Intel Core i9-13900K, logical CPU 4, Linux x86-64. icuz built with
  `zig build bench-build` (ReleaseFast), unstripped. ICU 78.3 is the
  conda-forge package `icu-78.3-h33c6efd_0` built with GCC 13
  `-O2 -std=c++17`.
- Five icuz rounds and three ICU rounds, alternating; every row
  reports the minimum across rounds. Both harnesses generate identical
  inputs and divide by the UTF-8 byte length.
- The ICU harness is unchanged (`bench/icu_bench.cpp` `6baac05f...`).
  Host load averaged five to eight during the pass.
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
| NFC ASCII (utf16 reuse) | 0.086 ns/B | 0.493 ns/B | 5.73x |
| NFC mixed (utf16 reuse) | 0.846 ns/B | 1.363 ns/B | 1.61x |
| NFC Chinese (utf16 reuse) | 0.047 ns/B | 0.392 ns/B | 8.34x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.375 ns/B | 7.50x |
| NFC jamo (utf16 reuse) | 0.522 ns/B | 1.075 ns/B | 2.06x |
| NFC e+marks (utf16 reuse) | 4.447 ns/B | 8.923 ns/B | 2.01x |
| NFC Georgian (utf16 reuse) | 0.167 ns/B | 0.376 ns/B | 2.25x |
| NFC Hebrew (utf16 reuse) | 0.388 ns/B | 0.619 ns/B | 1.60x |
| NFC Arabic (utf16 reuse) | 0.211 ns/B | 0.528 ns/B | 2.50x |
| NFC Devanagari (utf16 reuse) | 0.201 ns/B | 0.509 ns/B | 2.53x |
| NFC Thai (utf16 reuse) | 0.242 ns/B | 0.493 ns/B | 2.04x |
| NFC Amharic (utf16 reuse) | 0.274 ns/B | 0.473 ns/B | 1.73x |
| NFC Korean (utf16 reuse) | 0.040 ns/B | 0.495 ns/B | 12.38x |
| isNormalized ASCII (utf16) | 0.068 ns/B | 0.399 ns/B | 5.87x |
| isNormalized mixed (utf16) | 0.332 ns/B | 0.806 ns/B | 2.43x |
| isNormalized Chinese (utf16) | 0.162 ns/B | 0.465 ns/B | 2.87x |
| isNormalized Georgian (utf16) | 0.151 ns/B | 0.354 ns/B | 2.34x |
| lower ASCII (utf16) | 0.106 ns/B | 0.895 ns/B | 8.44x |
| lower mixed (utf16) | 0.598 ns/B | 0.946 ns/B | 1.58x |
| case fold mixed (utf16) | 0.665 ns/B | 1.035 ns/B | 1.56x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.890 ns/B | 12.989 ns/B | 14.59x |
| grapheme mixed | 2.104 ns/B | 7.559 ns/B | 3.59x |
| word ASCII | 1.636 ns/B | 6.256 ns/B | 3.82x |
| word mixed | 4.064 ns/B | 8.529 ns/B | 2.10x |
| word Thai dictionary | 7.809 ns/B | 18.367 ns/B | 2.35x |
| word CJK dictionary | 14.200 ns/B | 39.226 ns/B | 2.76x |
| line break mixed | 2.558 ns/B | 3.547 ns/B | 1.39x |
| line break ASCII | 2.736 ns/B | 4.347 ns/B | 1.59x |
| line break Chinese | 2.394 ns/B | 4.746 ns/B | 1.98x |
| sentence mixed | 1.577 ns/B | 2.786 ns/B | 1.77x |
| sentence ASCII | 1.352 ns/B | 3.685 ns/B | 2.73x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.186 ns/B | 8.193 ns/B | 3.75x |
| UCA sort key mixed (reuse) | 4.032 ns/B | 6.427 ns/B | 1.59x |
| UCA sort key Swedish (reuse) | 4.656 ns/B | 7.253 ns/B | 1.56x |
| UCA sort key German phonebook | 5.378 ns/B | 9.864 ns/B | 1.83x |
| UCA sort key Chinese pinyin | 1.339 ns/B | 3.485 ns/B | 2.60x |
| UCA sort key mixed (utf16) | 3.954 ns/B | 6.427 ns/B | 1.63x |
| UCA sort key Swedish (utf16) | 4.398 ns/B | 7.253 ns/B | 1.65x |
| UCA sort key Chinese pinyin (utf16) | 1.080 ns/B | 3.485 ns/B | 3.23x |
| UCA compare mixed (assume valid) | 10.065 ns/op | 50.547 ns/op | 5.02x |
| UCA compare mixed early (assume valid) | 4.010 ns/op | 9.273 ns/op | 2.31x |
| UCA compare Swedish (assume valid) | 6.014 ns/op | 135.777 ns/op | 22.58x |
| UCA compare mixed (utf16) | 5.013 ns/op | 50.547 ns/op | 10.08x |
| UCA compare mixed early (utf16) | 2.765 ns/op | 9.273 ns/op | 3.35x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.622 ns/B | 1.071 ns/B | 1.72x |
| UTF-8 -> GBK Chinese | 0.534 ns/B | 1.233 ns/B | 2.31x |
| UTF-8 -> EUC-KR Korean | 0.758 ns/B | 1.246 ns/B | 1.64x |
| GBK -> UTF-8 Chinese | 1.327 ns/B | 2.436 ns/B | 1.84x |
| UTF-16LE -> UTF-8 Chinese | 0.122 ns/B | 0.369 ns/B | 3.02x |
| GBK -> UTF-16LE Chinese | 0.675 ns/B | 2.283 ns/B | 3.38x |
| UTF-8 -> UTF-32LE ASCII | 0.119 ns/B | 3.060 ns/B | 25.71x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.342 ns/B | 30.79x |
| UTF-16LE -> UTF-32LE ASCII | 0.184 ns/B | 0.525 ns/B | 2.85x |
| UTF-16LE -> UTF-32LE Chinese | 0.068 ns/B | 0.178 ns/B | 2.62x |
| UTF-32LE -> UTF-16LE ASCII | 0.250 ns/B | 0.590 ns/B | 2.36x |
| UTF-32LE -> UTF-16LE Chinese | 0.090 ns/B | 0.270 ns/B | 3.00x |
| windows-1252 -> UTF-8 accents | 0.664 ns/B | 1.172 ns/B | 1.77x |
| UTF-8 -> windows-1252 accents | 0.627 ns/B | 1.139 ns/B | 1.82x |
| IBM866 -> UTF-8 Russian | 0.540 ns/B | 1.098 ns/B | 2.03x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.356 ns/op | 6.009 ns/op | 16.88x |
| Script | 0.354 ns/op | 7.568 ns/op | 21.38x |
| Canonical_Combining_Class | 0.355 ns/op | 8.583 ns/op | 24.18x |
| UnicodeSet contains | 0.451 ns/op | 17.399 ns/op | 38.58x |
| UnicodeSet closeOver Alphabetic | 369.535 ns/op | 109206.312 ns/op | 295.52x |
| search word | 20.306 ns/op | 394.434 ns/op | 19.42x |
| search missing | 88.141 ns/op | 3260.722 ns/op | 36.99x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 9.335 ns/B | 182.912 ns/B | 19.59x |
| Greek-Latin-BGN | 11.913 ns/B | 79.002 ns/B | 6.63x |
| Katakana-Latin-BGN | 16.426 ns/B | 45.972 ns/B | 2.80x |
| Amharic-Latin-BGN | 9.431 ns/B | 28.624 ns/B | 3.04x |
| Russian-Latin-BGN | 14.108 ns/B | 48.678 ns/B | 3.45x |
| Ukrainian-Latin-BGN | 11.446 ns/B | 44.144 ns/B | 3.86x |
| Arabic shaping (utf16 into) | 3.072 ns/B | 4.702 ns/B | 1.53x |
| Arabic shaping (utf16) | 3.264 ns/B | 4.702 ns/B | 1.44x |
| Arabic shaping (into) | 3.897 ns/B | 4.702 ns/B | 1.21x |
| Arabic shaping | 3.957 ns/B | 4.702 ns/B | 1.19x |
| spoof bidi skeleton | 96.533 ns/op | 293.431 ns/op | 3.04x |
| idna toASCII (into) | 202.127 ns/op | 334.018 ns/op | 1.65x |
| idna toUnicode (into) | 122.549 ns/op | 192.107 ns/op | 1.57x |
| plural en | 10.436 ns/op | 44.028 ns/op | 4.22x |
| date full format | 62.314 ns/op | 1142.801 ns/op | 18.34x |
| char name | 18.510 ns/op | 54.801 ns/op | 2.96x |
| find by name | 124.289 ns/op | 37271.761 ns/op | 299.88x |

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

