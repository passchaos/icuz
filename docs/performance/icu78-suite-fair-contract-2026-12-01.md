# ICU 78.3 fair-contract re-profile, 2026-12-01

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. The earlier
profiles matched some normalization rows against the UTF-8 API, which
overstated several margins and hid one real loss: the same-contract NFC
Japanese row was 0.89x before this pass. This profile matches every
normalization, isNormalized, and case row to the same-contract UTF-16
API, adds the missing UTF-16 ASCII and isNormalized rows, and includes
six fast paths: the vectorized NFC kana/CJK quick check, the Hangul-led
run in the same quick check, the batched jamo run in the UTF-16 fused
scan, the Georgian run in `isNormalizedUtf16`, the CJK-gated NFD answer
in the UTF-16 sort key decode, and the exact UTF-16 shaping allocation.

All 81 mapped rows lead. The former Japanese loss is now 7.6x, Chinese
UTF-16 is 8.2x, Korean UTF-16 is 11.6x, jamo UTF-16 is 2.2x, Arabic
shaping (utf16) is 1.40x, and isNormalized Georgian is 1.7x. The
thinnest same-contract rows are UCA sort key mixed (utf16) 1.28x and
Arabic shaping (utf16) 1.40x; the UTF-8 convenience rows for the same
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
| NFC ASCII (utf16 reuse) | 0.095 ns/B | 0.495 ns/B | 5.21x |
| NFC mixed (utf16 reuse) | 0.900 ns/B | 1.367 ns/B | 1.52x |
| NFC Chinese (utf16 reuse) | 0.048 ns/B | 0.392 ns/B | 8.17x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.378 ns/B | 7.56x |
| NFC jamo (utf16 reuse) | 0.505 ns/B | 1.100 ns/B | 2.18x |
| NFC e+marks (utf16 reuse) | 4.462 ns/B | 8.982 ns/B | 2.01x |
| NFC Georgian (utf16 reuse) | 0.168 ns/B | 0.376 ns/B | 2.24x |
| NFC Hebrew (utf16 reuse) | 0.388 ns/B | 0.545 ns/B | 1.40x |
| NFC Arabic (utf16 reuse) | 0.211 ns/B | 0.551 ns/B | 2.61x |
| NFC Devanagari (utf16 reuse) | 0.201 ns/B | 0.516 ns/B | 2.57x |
| NFC Thai (utf16 reuse) | 0.241 ns/B | 0.484 ns/B | 2.01x |
| NFC Amharic (utf16 reuse) | 0.227 ns/B | 0.485 ns/B | 2.14x |
| NFC Korean (utf16 reuse) | 0.042 ns/B | 0.485 ns/B | 11.55x |
| isNormalized ASCII (utf16) | 0.055 ns/B | 0.402 ns/B | 7.31x |
| isNormalized mixed (utf16) | 0.305 ns/B | 0.835 ns/B | 2.74x |
| isNormalized Chinese (utf16) | 0.151 ns/B | 0.470 ns/B | 3.11x |
| isNormalized Georgian (utf16) | 0.204 ns/B | 0.343 ns/B | 1.68x |
| lower ASCII (utf16) | 0.114 ns/B | 0.901 ns/B | 7.90x |
| lower mixed (utf16) | 0.602 ns/B | 0.953 ns/B | 1.58x |
| case fold mixed (utf16) | 0.702 ns/B | 1.034 ns/B | 1.47x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.900 ns/B | 12.679 ns/B | 14.09x |
| grapheme mixed | 2.107 ns/B | 7.619 ns/B | 3.62x |
| word ASCII | 1.647 ns/B | 6.209 ns/B | 3.77x |
| word mixed | 4.089 ns/B | 8.545 ns/B | 2.09x |
| word Thai dictionary | 7.845 ns/B | 18.156 ns/B | 2.31x |
| word CJK dictionary | 14.351 ns/B | 39.359 ns/B | 2.74x |
| line break mixed | 2.551 ns/B | 3.571 ns/B | 1.40x |
| line break ASCII | 2.732 ns/B | 4.350 ns/B | 1.59x |
| line break Chinese | 2.411 ns/B | 4.774 ns/B | 1.98x |
| sentence mixed | 1.588 ns/B | 2.777 ns/B | 1.75x |
| sentence ASCII | 1.329 ns/B | 3.691 ns/B | 2.78x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.150 ns/B | 8.239 ns/B | 3.83x |
| UCA sort key mixed (reuse) | 5.315 ns/B | 6.543 ns/B | 1.23x |
| UCA sort key Swedish (reuse) | 5.600 ns/B | 7.273 ns/B | 1.30x |
| UCA sort key German phonebook | 5.751 ns/B | 9.902 ns/B | 1.72x |
| UCA sort key Chinese pinyin | 1.377 ns/B | 3.429 ns/B | 2.49x |
| UCA sort key mixed (utf16) | 5.104 ns/B | 6.543 ns/B | 1.28x |
| UCA sort key Swedish (utf16) | 5.226 ns/B | 7.273 ns/B | 1.39x |
| UCA sort key Chinese pinyin (utf16) | 1.192 ns/B | 3.429 ns/B | 2.88x |
| UCA compare mixed (assume valid) | 11.025 ns/op | 51.234 ns/op | 4.65x |
| UCA compare mixed early (assume valid) | 3.761 ns/op | 9.562 ns/op | 2.54x |
| UCA compare Swedish (assume valid) | 6.014 ns/op | 135.617 ns/op | 22.55x |
| UCA compare mixed (utf16) | 5.027 ns/op | 51.234 ns/op | 10.19x |
| UCA compare mixed early (utf16) | 2.758 ns/op | 9.562 ns/op | 3.47x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.816 ns/B | 1.072 ns/B | 1.31x |
| UTF-8 -> GBK Chinese | 0.799 ns/B | 1.237 ns/B | 1.55x |
| UTF-8 -> EUC-KR Korean | 0.756 ns/B | 1.223 ns/B | 1.62x |
| GBK -> UTF-8 Chinese | 1.345 ns/B | 2.443 ns/B | 1.82x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.371 ns/B | 3.07x |
| GBK -> UTF-16LE Chinese | 0.674 ns/B | 2.302 ns/B | 3.42x |
| UTF-8 -> UTF-32LE ASCII | 0.119 ns/B | 3.078 ns/B | 25.87x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.335 ns/B | 30.74x |
| UTF-16LE -> UTF-32LE ASCII | 0.168 ns/B | 0.525 ns/B | 3.12x |
| UTF-16LE -> UTF-32LE Chinese | 0.063 ns/B | 0.179 ns/B | 2.84x |
| UTF-32LE -> UTF-16LE ASCII | 0.239 ns/B | 0.594 ns/B | 2.49x |
| UTF-32LE -> UTF-16LE Chinese | 0.094 ns/B | 0.267 ns/B | 2.84x |
| windows-1252 -> UTF-8 accents | 0.673 ns/B | 1.180 ns/B | 1.75x |
| UTF-8 -> windows-1252 accents | 0.797 ns/B | 1.138 ns/B | 1.43x |
| IBM866 -> UTF-8 Russian | 0.539 ns/B | 1.101 ns/B | 2.04x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.356 ns/op | 6.009 ns/op | 16.88x |
| Script | 0.354 ns/op | 7.498 ns/op | 21.18x |
| Canonical_Combining_Class | 0.354 ns/op | 8.588 ns/op | 24.26x |
| UnicodeSet contains | 0.451 ns/op | 17.355 ns/op | 38.48x |
| UnicodeSet closeOver Alphabetic | 394.780 ns/op | 109392.557 ns/op | 277.10x |
| search word | 18.911 ns/op | 388.468 ns/op | 20.54x |
| search missing | 100.954 ns/op | 3244.402 ns/op | 32.14x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 8.574 ns/B | 182.974 ns/B | 21.34x |
| Greek-Latin-BGN | 11.861 ns/B | 78.850 ns/B | 6.65x |
| Katakana-Latin-BGN | 16.332 ns/B | 46.241 ns/B | 2.83x |
| Amharic-Latin-BGN | 9.785 ns/B | 28.622 ns/B | 2.93x |
| Russian-Latin-BGN | 13.782 ns/B | 48.614 ns/B | 3.53x |
| Ukrainian-Latin-BGN | 11.567 ns/B | 44.284 ns/B | 3.83x |
| Arabic shaping | 4.128 ns/B | 4.775 ns/B | 1.16x |
| Arabic shaping (utf16) | 3.418 ns/B | 4.775 ns/B | 1.40x |
| spoof bidi skeleton | 97.342 ns/op | 293.121 ns/op | 3.01x |
| idna toASCII | 204.913 ns/op | 335.064 ns/op | 1.64x |
| idna toUnicode | 126.675 ns/op | 194.050 ns/op | 1.53x |
| plural en | 10.413 ns/op | 43.200 ns/op | 4.15x |
| date full format | 62.925 ns/op | 1138.772 ns/op | 18.10x |
| char name | 18.510 ns/op | 55.103 ns/op | 2.98x |
| find by name | 124.275 ns/op | 37141.233 ns/op | 298.86x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows in the earlier profiles measure the
  convenience API and are not comparable to `unorm2_normalize`; where
  both were reported, the UTF-16 row is the fair one.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows. The UTF-8 rows are
  slower, so the same-contract margins are at least the listed values;
  the thinnest same-contract collation row is UCA sort key mixed
  (utf16) at 1.28x, and the Chinese pinyin row is 2.88x after the
  CJK-gated NFD answer.
- The shaping table likewise lists the UTF-16 row (same contract as
  `u_shapeArabic`) and the UTF-8 convenience row; the same-contract
  Arabic shaping margin is 1.40x after the exact allocation.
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
  sort keys skip the NFD rescan when every decoded scalar is inert, and
  the UTF-16 shaping result is allocated exactly because shaping never
  changes the supplementary scalar count.

## Validation

- Debug test step: 543 passed, two environment-gated skips (545 total).
- ReleaseSafe native: 545 passed.
- The thousand-case mixed-script differential test compares the UTF-16
  path against the codepoint path for all four forms and includes
  Georgian letters, U+10FC, the Hangul syllables and jamo, and the
  block edges. Explicit tests pin dakuten composition, Hangul runs with
  ASCII punctuation, trailing jamo T composition, marks after ASCII or
  a space, batched jamo bridges, the NFC block edges, and the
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
