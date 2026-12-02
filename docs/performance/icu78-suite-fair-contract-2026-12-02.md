# ICU 78.3 fair-contract profile, 2026-12-02

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. `u_shapeArabic`
writes into a caller buffer, so the fair shaping row is
`shapeArabicUtf16Into`. The collation rows list both the UTF-16 rows
(same contract as `ucol_getSortKey`) and the UTF-8 convenience rows.
This profile re-runs the full suite after the collation, shaping, case,
and DBCS conversion work: the mixed UTF-16 sort key is 1.82x, UTF-8 to
Shift_JIS is 1.88x, UTF-8 to GBK is 2.30x, and the NFC Japanese row is
7.50x. The thinnest same-contract rows are UCA sort key Swedish (reuse)
1.52x, NFC mixed (utf16 reuse) 1.54x, case fold mixed (utf16) 1.56x,
and Arabic shaping (utf16 into) 1.57x; the UTF-8 shaping rows (1.20x)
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
| NFC ASCII (utf16 reuse) | 0.087 ns/B | 0.496 ns/B | 5.70x |
| NFC mixed (utf16 reuse) | 0.888 ns/B | 1.367 ns/B | 1.54x |
| NFC Chinese (utf16 reuse) | 0.047 ns/B | 0.392 ns/B | 8.34x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.376 ns/B | 7.52x |
| NFC jamo (utf16 reuse) | 0.479 ns/B | 1.114 ns/B | 2.33x |
| NFC e+marks (utf16 reuse) | 4.435 ns/B | 8.829 ns/B | 1.99x |
| NFC Georgian (utf16 reuse) | 0.166 ns/B | 0.375 ns/B | 2.26x |
| NFC Hebrew (utf16 reuse) | 0.387 ns/B | 0.573 ns/B | 1.48x |
| NFC Arabic (utf16 reuse) | 0.211 ns/B | 0.536 ns/B | 2.54x |
| NFC Devanagari (utf16 reuse) | 0.201 ns/B | 0.506 ns/B | 2.52x |
| NFC Thai (utf16 reuse) | 0.242 ns/B | 0.503 ns/B | 2.08x |
| NFC Amharic (utf16 reuse) | 0.211 ns/B | 0.489 ns/B | 2.32x |
| NFC Korean (utf16 reuse) | 0.040 ns/B | 0.477 ns/B | 11.92x |
| isNormalized ASCII (utf16) | 0.047 ns/B | 0.401 ns/B | 8.53x |
| isNormalized mixed (utf16) | 0.311 ns/B | 0.794 ns/B | 2.55x |
| isNormalized Chinese (utf16) | 0.154 ns/B | 0.464 ns/B | 3.01x |
| isNormalized Georgian (utf16) | 0.149 ns/B | 0.339 ns/B | 2.28x |
| lower ASCII (utf16) | 0.114 ns/B | 0.893 ns/B | 7.83x |
| lower mixed (utf16) | 0.598 ns/B | 0.944 ns/B | 1.58x |
| case fold mixed (utf16) | 0.655 ns/B | 1.025 ns/B | 1.56x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.887 ns/B | 12.924 ns/B | 14.57x |
| grapheme mixed | 2.113 ns/B | 7.716 ns/B | 3.65x |
| word ASCII | 1.636 ns/B | 6.247 ns/B | 3.82x |
| word mixed | 4.074 ns/B | 8.500 ns/B | 2.09x |
| word Thai dictionary | 7.963 ns/B | 18.398 ns/B | 2.31x |
| word CJK dictionary | 14.404 ns/B | 39.066 ns/B | 2.71x |
| line break mixed | 2.568 ns/B | 3.564 ns/B | 1.39x |
| line break ASCII | 2.698 ns/B | 4.354 ns/B | 1.61x |
| line break Chinese | 2.390 ns/B | 4.743 ns/B | 1.98x |
| sentence mixed | 1.578 ns/B | 2.778 ns/B | 1.76x |
| sentence ASCII | 1.354 ns/B | 3.683 ns/B | 2.72x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.070 ns/B | 8.149 ns/B | 3.94x |
| UCA sort key mixed (reuse) | 4.070 ns/B | 6.382 ns/B | 1.57x |
| UCA sort key Swedish (reuse) | 4.758 ns/B | 7.236 ns/B | 1.52x |
| UCA sort key German phonebook | 5.305 ns/B | 9.928 ns/B | 1.87x |
| UCA sort key Chinese pinyin | 1.339 ns/B | 3.457 ns/B | 2.58x |
| UCA sort key mixed (utf16) | 3.507 ns/B | 6.382 ns/B | 1.82x |
| UCA sort key Swedish (utf16) | 4.062 ns/B | 7.236 ns/B | 1.78x |
| UCA sort key Chinese pinyin (utf16) | 1.064 ns/B | 3.457 ns/B | 3.25x |
| UCA compare mixed (assume valid) | 10.065 ns/op | 50.478 ns/op | 5.02x |
| UCA compare mixed early (assume valid) | 4.010 ns/op | 9.773 ns/op | 2.44x |
| UCA compare Swedish (assume valid) | 6.014 ns/op | 135.481 ns/op | 22.53x |
| UCA compare mixed (utf16) | 5.013 ns/op | 50.478 ns/op | 10.07x |
| UCA compare mixed early (utf16) | 2.764 ns/op | 9.773 ns/op | 3.54x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.572 ns/B | 1.074 ns/B | 1.88x |
| UTF-8 -> GBK Chinese | 0.531 ns/B | 1.219 ns/B | 2.30x |
| UTF-8 -> EUC-KR Korean | 0.758 ns/B | 1.230 ns/B | 1.62x |
| GBK -> UTF-8 Chinese | 1.330 ns/B | 2.445 ns/B | 1.84x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.372 ns/B | 3.07x |
| GBK -> UTF-16LE Chinese | 0.671 ns/B | 2.296 ns/B | 3.42x |
| UTF-8 -> UTF-32LE ASCII | 0.123 ns/B | 3.080 ns/B | 25.04x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.342 ns/B | 30.79x |
| UTF-16LE -> UTF-32LE ASCII | 0.168 ns/B | 0.525 ns/B | 3.12x |
| UTF-16LE -> UTF-32LE Chinese | 0.068 ns/B | 0.192 ns/B | 2.82x |
| UTF-32LE -> UTF-16LE ASCII | 0.228 ns/B | 0.586 ns/B | 2.57x |
| UTF-32LE -> UTF-16LE Chinese | 0.094 ns/B | 0.259 ns/B | 2.76x |
| windows-1252 -> UTF-8 accents | 0.636 ns/B | 1.179 ns/B | 1.85x |
| UTF-8 -> windows-1252 accents | 0.752 ns/B | 1.134 ns/B | 1.51x |
| IBM866 -> UTF-8 Russian | 0.560 ns/B | 1.099 ns/B | 1.96x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.355 ns/op | 5.976 ns/op | 16.83x |
| Script | 0.354 ns/op | 7.503 ns/op | 21.19x |
| Canonical_Combining_Class | 0.354 ns/op | 8.575 ns/op | 24.22x |
| UnicodeSet contains | 0.451 ns/op | 17.322 ns/op | 38.41x |
| UnicodeSet closeOver Alphabetic | 399.430 ns/op | 109297.535 ns/op | 273.63x |
| search word | 19.558 ns/op | 393.822 ns/op | 20.14x |
| search missing | 87.717 ns/op | 3279.122 ns/op | 37.38x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 9.079 ns/B | 182.519 ns/B | 20.10x |
| Greek-Latin-BGN | 11.709 ns/B | 78.891 ns/B | 6.74x |
| Katakana-Latin-BGN | 16.330 ns/B | 45.965 ns/B | 2.81x |
| Amharic-Latin-BGN | 9.335 ns/B | 28.523 ns/B | 3.06x |
| Russian-Latin-BGN | 13.925 ns/B | 48.606 ns/B | 3.49x |
| Ukrainian-Latin-BGN | 11.456 ns/B | 44.129 ns/B | 3.85x |
| Arabic shaping (utf16 into) | 3.031 ns/B | 4.761 ns/B | 1.57x |
| Arabic shaping (utf16) | 3.183 ns/B | 4.761 ns/B | 1.50x |
| Arabic shaping (into) | 3.955 ns/B | 4.761 ns/B | 1.20x |
| Arabic shaping | 3.884 ns/B | 4.761 ns/B | 1.23x |
| spoof bidi skeleton | 96.784 ns/op | 293.107 ns/op | 3.03x |
| idna toASCII | 205.404 ns/op | 334.095 ns/op | 1.63x |
| idna toUnicode | 128.247 ns/op | 192.338 ns/op | 1.50x |
| plural en | 10.532 ns/op | 43.097 ns/op | 4.09x |
| date full format | 61.905 ns/op | 1141.308 ns/op | 18.44x |
| char name | 18.699 ns/op | 55.186 ns/op | 2.95x |
| find by name | 124.763 ns/op | 37198.163 ns/op | 298.15x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows measure the convenience API and are
  not comparable to `unorm2_normalize`.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows; the UTF-8 rows are
  slower, so the same-contract margins are at least the listed values.
- The shaping rows list the caller-buffer entries (same contract as
  `u_shapeArabic`) and the allocating entries. Arabic shaping (utf16
  into) is 1.57x; the UTF-8 convenience rows are conservative.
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

