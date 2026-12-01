# ICU 78.3 fair-contract re-profile, 2026-12-01

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. The earlier
profiles matched some normalization rows against the UTF-8 API, which
overstated several margins and hid one real loss: the same-contract NFC
Japanese row was 0.89x before this pass. This profile matches every
normalization, isNormalized, and case row to the same-contract UTF-16
API, adds the missing UTF-16 ASCII and isNormalized rows, and includes
five fast paths: the vectorized NFC kana/CJK quick check, the Hangul-led
run in the same quick check, the batched jamo run in the UTF-16 fused
scan, the Georgian run in `isNormalizedUtf16`, and the CJK-gated NFD
answer in the UTF-16 sort key decode.

All 81 mapped rows lead. The former Japanese loss is now 7.5x, Chinese
UTF-16 is 8.2x, Korean UTF-16 is 12.0x, jamo UTF-16 is 2.3x, and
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
| NFC ASCII (utf16 reuse) | 0.092 ns/B | 0.492 ns/B | 5.35x |
| NFC mixed (utf16 reuse) | 0.880 ns/B | 1.368 ns/B | 1.55x |
| NFC Chinese (utf16 reuse) | 0.048 ns/B | 0.391 ns/B | 8.15x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.377 ns/B | 7.54x |
| NFC jamo (utf16 reuse) | 0.479 ns/B | 1.096 ns/B | 2.29x |
| NFC e+marks (utf16 reuse) | 4.523 ns/B | 8.933 ns/B | 1.98x |
| NFC Georgian (utf16 reuse) | 0.168 ns/B | 0.381 ns/B | 2.27x |
| NFC Hebrew (utf16 reuse) | 0.391 ns/B | 0.634 ns/B | 1.62x |
| NFC Arabic (utf16 reuse) | 0.214 ns/B | 0.540 ns/B | 2.52x |
| NFC Devanagari (utf16 reuse) | 0.202 ns/B | 0.507 ns/B | 2.51x |
| NFC Thai (utf16 reuse) | 0.241 ns/B | 0.477 ns/B | 1.98x |
| NFC Amharic (utf16 reuse) | 0.227 ns/B | 0.536 ns/B | 2.36x |
| NFC Korean (utf16 reuse) | 0.041 ns/B | 0.490 ns/B | 11.95x |
| isNormalized ASCII (utf16) | 0.056 ns/B | 0.401 ns/B | 7.16x |
| isNormalized mixed (utf16) | 0.306 ns/B | 0.811 ns/B | 2.65x |
| isNormalized Chinese (utf16) | 0.155 ns/B | 0.466 ns/B | 3.01x |
| isNormalized Georgian (utf16) | 0.149 ns/B | 0.337 ns/B | 2.26x |
| lower ASCII (utf16) | 0.106 ns/B | 0.900 ns/B | 8.49x |
| lower mixed (utf16) | 0.596 ns/B | 0.956 ns/B | 1.60x |
| case fold mixed (utf16) | 0.705 ns/B | 1.015 ns/B | 1.44x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.902 ns/B | 12.940 ns/B | 14.35x |
| grapheme mixed | 2.115 ns/B | 7.644 ns/B | 3.61x |
| word ASCII | 1.635 ns/B | 6.162 ns/B | 3.77x |
| word mixed | 4.009 ns/B | 8.557 ns/B | 2.13x |
| word Thai dictionary | 7.818 ns/B | 18.342 ns/B | 2.35x |
| word CJK dictionary | 14.376 ns/B | 39.459 ns/B | 2.74x |
| line break mixed | 2.572 ns/B | 3.561 ns/B | 1.38x |
| line break ASCII | 2.748 ns/B | 4.338 ns/B | 1.58x |
| line break Chinese | 2.392 ns/B | 4.746 ns/B | 1.98x |
| sentence mixed | 1.590 ns/B | 2.768 ns/B | 1.74x |
| sentence ASCII | 1.411 ns/B | 3.683 ns/B | 2.61x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.148 ns/B | 8.122 ns/B | 3.78x |
| UCA sort key mixed (reuse) | 5.575 ns/B | 6.542 ns/B | 1.17x |
| UCA sort key Swedish (reuse) | 5.535 ns/B | 7.229 ns/B | 1.31x |
| UCA sort key German phonebook | 5.886 ns/B | 9.785 ns/B | 1.66x |
| UCA sort key Chinese pinyin | 1.350 ns/B | 3.482 ns/B | 2.58x |
| UCA sort key mixed (utf16) | 5.120 ns/B | 6.542 ns/B | 1.28x |
| UCA sort key Swedish (utf16) | 5.233 ns/B | 7.229 ns/B | 1.38x |
| UCA sort key Chinese pinyin (utf16) | 1.206 ns/B | 3.482 ns/B | 2.89x |
| UCA compare mixed (assume valid) | 10.982 ns/op | 51.225 ns/op | 4.66x |
| UCA compare mixed early (assume valid) | 3.908 ns/op | 9.282 ns/op | 2.38x |
| UCA compare Swedish (assume valid) | 6.014 ns/op | 135.633 ns/op | 22.55x |
| UCA compare mixed (utf16) | 5.013 ns/op | 51.225 ns/op | 10.22x |
| UCA compare mixed early (utf16) | 2.758 ns/op | 9.282 ns/op | 3.37x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.820 ns/B | 1.073 ns/B | 1.31x |
| UTF-8 -> GBK Chinese | 0.801 ns/B | 1.224 ns/B | 1.53x |
| UTF-8 -> EUC-KR Korean | 0.757 ns/B | 1.234 ns/B | 1.63x |
| GBK -> UTF-8 Chinese | 1.345 ns/B | 2.443 ns/B | 1.82x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.371 ns/B | 3.07x |
| GBK -> UTF-16LE Chinese | 0.672 ns/B | 2.290 ns/B | 3.41x |
| UTF-8 -> UTF-32LE ASCII | 0.118 ns/B | 3.058 ns/B | 25.92x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.326 ns/B | 30.68x |
| UTF-16LE -> UTF-32LE ASCII | 0.170 ns/B | 0.528 ns/B | 3.11x |
| UTF-16LE -> UTF-32LE Chinese | 0.066 ns/B | 0.186 ns/B | 2.82x |
| UTF-32LE -> UTF-16LE ASCII | 0.237 ns/B | 0.590 ns/B | 2.49x |
| UTF-32LE -> UTF-16LE Chinese | 0.093 ns/B | 0.268 ns/B | 2.88x |
| windows-1252 -> UTF-8 accents | 0.667 ns/B | 1.172 ns/B | 1.76x |
| UTF-8 -> windows-1252 accents | 0.794 ns/B | 1.132 ns/B | 1.43x |
| IBM866 -> UTF-8 Russian | 0.570 ns/B | 1.096 ns/B | 1.92x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.357 ns/op | 5.999 ns/op | 16.80x |
| Script | 0.355 ns/op | 7.531 ns/op | 21.21x |
| Canonical_Combining_Class | 0.355 ns/op | 8.593 ns/op | 24.21x |
| UnicodeSet contains | 0.451 ns/op | 17.367 ns/op | 38.51x |
| UnicodeSet closeOver Alphabetic | 388.355 ns/op | 109533.637 ns/op | 282.05x |
| search word | 19.211 ns/op | 387.989 ns/op | 20.20x |
| search missing | 100.665 ns/op | 3290.926 ns/op | 32.69x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 8.796 ns/B | 182.430 ns/B | 20.74x |
| Greek-Latin-BGN | 12.163 ns/B | 78.992 ns/B | 6.49x |
| Katakana-Latin-BGN | 16.536 ns/B | 45.903 ns/B | 2.78x |
| Amharic-Latin-BGN | 10.053 ns/B | 28.592 ns/B | 2.84x |
| Russian-Latin-BGN | 14.113 ns/B | 48.812 ns/B | 3.46x |
| Ukrainian-Latin-BGN | 11.634 ns/B | 44.256 ns/B | 3.80x |
| Arabic shaping | 4.088 ns/B | 4.726 ns/B | 1.16x |
| Arabic shaping (utf16) | 3.583 ns/B | 4.726 ns/B | 1.32x |
| spoof bidi skeleton | 96.991 ns/op | 294.797 ns/op | 3.04x |
| idna toASCII | 203.632 ns/op | 335.776 ns/op | 1.65x |
| idna toUnicode | 126.917 ns/op | 192.986 ns/op | 1.52x |
| plural en | 10.486 ns/op | 43.332 ns/op | 4.13x |
| date full format | 62.831 ns/op | 1140.305 ns/op | 18.15x |
| char name | 18.522 ns/op | 55.461 ns/op | 2.99x |
| find by name | 124.687 ns/op | 37314.084 ns/op | 299.26x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows in the earlier profiles measure the
  convenience API and are not comparable to `unorm2_normalize`; where
  both were reported, the UTF-16 row is the fair one.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows. The UTF-8 rows are
  slower, so the same-contract margins are at least the listed values;
  the thinnest same-contract collation row is UCA sort key mixed
  (utf16) at 1.28x, and the Chinese pinyin row is 2.89x after the
  CJK-gated NFD answer.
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
  batched run composer in the UTF-16 fused scan, the Georgian row uses
  the space-bridging run in `isNormalizedUtf16`, and CJK-leading UTF-16
  sort keys skip the NFD rescan when every decoded scalar is inert.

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
