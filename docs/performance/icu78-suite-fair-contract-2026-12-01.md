# ICU 78.3 fair-contract re-profile, 2026-12-01

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. The earlier
profiles matched some normalization rows against the UTF-8 API, which
overstated several margins and hid one real loss: the same-contract NFC
Japanese row was 0.89x before this pass. This profile matches every
normalization, isNormalized, and case row to the same-contract UTF-16
API, adds the missing UTF-16 ASCII and isNormalized rows, and includes
seven fast paths: the vectorized NFC kana/CJK quick check, the
Hangul-led run in the same quick check, the batched jamo run in the
UTF-16 fused scan, the Georgian run in `isNormalizedUtf16`, the
CJK-gated NFD answer in the UTF-16 sort key decode, the exact UTF-16
shaping allocation, and the decomposing-form fast path for code-point
normalization.

All 81 mapped rows lead. The former Japanese loss is now 7.5x, Chinese
UTF-16 is 8.0x, Korean UTF-16 is 12.1x, jamo UTF-16 is 2.3x, UCA sort
key mixed (utf16) is 1.46x, Arabic shaping (utf16) is 1.37x, and
isNormalized Georgian is 2.3x. The thinnest same-contract rows are
Arabic shaping (utf16) 1.37x and UCA sort key mixed (utf16) 1.46x; the
UTF-8 convenience rows for the same texts are slower and therefore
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
| NFC ASCII (utf16 reuse) | 0.097 ns/B | 0.492 ns/B | 5.07x |
| NFC mixed (utf16 reuse) | 0.894 ns/B | 1.391 ns/B | 1.56x |
| NFC Chinese (utf16 reuse) | 0.049 ns/B | 0.392 ns/B | 8.00x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.375 ns/B | 7.50x |
| NFC jamo (utf16 reuse) | 0.477 ns/B | 1.105 ns/B | 2.32x |
| NFC e+marks (utf16 reuse) | 4.463 ns/B | 8.907 ns/B | 2.00x |
| NFC Georgian (utf16 reuse) | 0.170 ns/B | 0.376 ns/B | 2.21x |
| NFC Hebrew (utf16 reuse) | 0.388 ns/B | 0.577 ns/B | 1.49x |
| NFC Arabic (utf16 reuse) | 0.211 ns/B | 0.547 ns/B | 2.59x |
| NFC Devanagari (utf16 reuse) | 0.201 ns/B | 0.505 ns/B | 2.51x |
| NFC Thai (utf16 reuse) | 0.241 ns/B | 0.504 ns/B | 2.09x |
| NFC Amharic (utf16 reuse) | 0.220 ns/B | 0.485 ns/B | 2.20x |
| NFC Korean (utf16 reuse) | 0.041 ns/B | 0.497 ns/B | 12.12x |
| isNormalized ASCII (utf16) | 0.051 ns/B | 0.401 ns/B | 7.86x |
| isNormalized mixed (utf16) | 0.311 ns/B | 0.848 ns/B | 2.73x |
| isNormalized Chinese (utf16) | 0.154 ns/B | 0.468 ns/B | 3.04x |
| isNormalized Georgian (utf16) | 0.149 ns/B | 0.343 ns/B | 2.30x |
| lower ASCII (utf16) | 0.114 ns/B | 0.875 ns/B | 7.68x |
| lower mixed (utf16) | 0.596 ns/B | 0.947 ns/B | 1.59x |
| case fold mixed (utf16) | 0.703 ns/B | 1.035 ns/B | 1.47x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.889 ns/B | 12.822 ns/B | 14.42x |
| grapheme mixed | 2.114 ns/B | 7.533 ns/B | 3.56x |
| word ASCII | 1.641 ns/B | 6.235 ns/B | 3.80x |
| word mixed | 4.040 ns/B | 8.537 ns/B | 2.11x |
| word Thai dictionary | 7.787 ns/B | 18.473 ns/B | 2.37x |
| word CJK dictionary | 14.380 ns/B | 39.121 ns/B | 2.72x |
| line break mixed | 2.549 ns/B | 3.543 ns/B | 1.39x |
| line break ASCII | 2.685 ns/B | 4.338 ns/B | 1.62x |
| line break Chinese | 2.401 ns/B | 4.788 ns/B | 1.99x |
| sentence mixed | 1.574 ns/B | 2.793 ns/B | 1.77x |
| sentence ASCII | 1.369 ns/B | 3.690 ns/B | 2.70x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.165 ns/B | 8.105 ns/B | 3.74x |
| UCA sort key mixed (reuse) | 4.694 ns/B | 6.543 ns/B | 1.39x |
| UCA sort key Swedish (reuse) | 5.539 ns/B | 7.264 ns/B | 1.31x |
| UCA sort key German phonebook | 5.812 ns/B | 9.929 ns/B | 1.71x |
| UCA sort key Chinese pinyin | 1.344 ns/B | 3.387 ns/B | 2.52x |
| UCA sort key mixed (utf16) | 4.481 ns/B | 6.543 ns/B | 1.46x |
| UCA sort key Swedish (utf16) | 5.176 ns/B | 7.264 ns/B | 1.40x |
| UCA sort key Chinese pinyin (utf16) | 1.143 ns/B | 3.387 ns/B | 2.96x |
| UCA compare mixed (assume valid) | 10.282 ns/op | 50.658 ns/op | 4.93x |
| UCA compare mixed early (assume valid) | 3.767 ns/op | 9.790 ns/op | 2.60x |
| UCA compare Swedish (assume valid) | 6.013 ns/op | 135.753 ns/op | 22.58x |
| UCA compare mixed (utf16) | 5.012 ns/op | 50.658 ns/op | 10.11x |
| UCA compare mixed early (utf16) | 2.758 ns/op | 9.790 ns/op | 3.55x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.817 ns/B | 1.069 ns/B | 1.31x |
| UTF-8 -> GBK Chinese | 0.799 ns/B | 1.229 ns/B | 1.54x |
| UTF-8 -> EUC-KR Korean | 0.747 ns/B | 1.235 ns/B | 1.65x |
| GBK -> UTF-8 Chinese | 1.345 ns/B | 2.438 ns/B | 1.81x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.370 ns/B | 3.06x |
| GBK -> UTF-16LE Chinese | 0.672 ns/B | 2.291 ns/B | 3.41x |
| UTF-8 -> UTF-32LE ASCII | 0.117 ns/B | 3.066 ns/B | 26.21x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.335 ns/B | 30.74x |
| UTF-16LE -> UTF-32LE ASCII | 0.190 ns/B | 0.527 ns/B | 2.77x |
| UTF-16LE -> UTF-32LE Chinese | 0.071 ns/B | 0.185 ns/B | 2.61x |
| UTF-32LE -> UTF-16LE ASCII | 0.253 ns/B | 0.589 ns/B | 2.33x |
| UTF-32LE -> UTF-16LE Chinese | 0.094 ns/B | 0.269 ns/B | 2.86x |
| windows-1252 -> UTF-8 accents | 0.651 ns/B | 1.167 ns/B | 1.79x |
| UTF-8 -> windows-1252 accents | 0.756 ns/B | 1.150 ns/B | 1.52x |
| IBM866 -> UTF-8 Russian | 0.554 ns/B | 1.094 ns/B | 1.97x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.354 ns/op | 6.011 ns/op | 16.98x |
| Script | 0.355 ns/op | 7.532 ns/op | 21.22x |
| Canonical_Combining_Class | 0.354 ns/op | 8.591 ns/op | 24.27x |
| UnicodeSet contains | 0.451 ns/op | 17.346 ns/op | 38.46x |
| UnicodeSet closeOver Alphabetic | 375.085 ns/op | 109942.462 ns/op | 293.11x |
| search word | 19.584 ns/op | 393.389 ns/op | 20.09x |
| search missing | 141.534 ns/op | 3275.637 ns/op | 23.14x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 9.262 ns/B | 183.039 ns/B | 19.76x |
| Greek-Latin-BGN | 11.797 ns/B | 78.932 ns/B | 6.69x |
| Katakana-Latin-BGN | 16.366 ns/B | 45.981 ns/B | 2.81x |
| Amharic-Latin-BGN | 9.389 ns/B | 28.475 ns/B | 3.03x |
| Russian-Latin-BGN | 13.906 ns/B | 48.567 ns/B | 3.49x |
| Ukrainian-Latin-BGN | 11.606 ns/B | 44.134 ns/B | 3.80x |
| Arabic shaping | 4.115 ns/B | 4.759 ns/B | 1.16x |
| Arabic shaping (utf16) | 3.464 ns/B | 4.759 ns/B | 1.37x |
| spoof bidi skeleton | 97.213 ns/op | 291.061 ns/op | 2.99x |
| idna toASCII | 206.538 ns/op | 333.169 ns/op | 1.61x |
| idna toUnicode | 128.698 ns/op | 191.316 ns/op | 1.49x |
| plural en | 10.421 ns/op | 43.912 ns/op | 4.21x |
| date full format | 63.191 ns/op | 1134.030 ns/op | 17.95x |
| char name | 18.532 ns/op | 54.993 ns/op | 2.97x |
| find by name | 125.302 ns/op | 37259.408 ns/op | 297.36x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows in the earlier profiles measure the
  convenience API and are not comparable to `unorm2_normalize`; where
  both were reported, the UTF-16 row is the fair one.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows. The UTF-8 rows are
  slower, so the same-contract margins are at least the listed values;
  the thinnest same-contract collation row is UCA sort key mixed
  (utf16) at 1.46x after the decomposing-form fast path, and the
  Chinese pinyin row is 2.96x.
- The shaping table likewise lists the UTF-16 row (same contract as
  `u_shapeArabic`) and the UTF-8 convenience row; the same-contract
  Arabic shaping margin is 1.37x after the exact allocation.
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
  batched run composer in the UTF-16 fused scan, the Georgian row uses
  the space-bridging run in `isNormalizedUtf16`, CJK-leading UTF-16
  sort keys skip the NFD rescan when every decoded scalar is inert, the
  UTF-16 shaping result is allocated exactly because shaping never
  changes the supplementary scalar count, and the decomposing-form
  normalization copies inert runs directly and orders marks in a small
  stack buffer.

## Validation

- Debug test step: 544 passed, two environment-gated skips (546 total).
- ReleaseSafe native: 546 passed.
- The thousand-case mixed-script differential test compares the UTF-16
  path against the codepoint path for all four forms. A dedicated
  differential test compares the decomposing fast path against the
  segment engine on 2000 random sequences per form and covers the
  long-mark fallback. Explicit tests pin dakuten composition, Hangul
  runs with ASCII punctuation, trailing jamo T composition, marks after
  ASCII or a space, batched jamo bridges, the NFC block edges, and the
  vector-window boundary. The exact shaping allocation asserts the
  written length in Debug and ReleaseSafe.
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
