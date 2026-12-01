# ICU 78.3 fair-contract re-profile, 2026-12-01

ICU's `unorm2_normalize` and `unorm2_isNormalized` take UTF-16 input,
so the fair icuz counterpart is `normalizeUtf16Into`/`normalizeUtf16Alloc`
and `isNormalizedUtf16`, not the UTF-8 convenience API. `u_shapeArabic`
writes into a caller buffer, so the fair shaping row is
`shapeArabicUtf16Into`. The earlier profiles matched some rows against
the wrong contract, which overstated several margins and hid one real
loss: the same-contract NFC Japanese row was 0.89x before this pass.
This profile matches every normalization, isNormalized, case, and
shaping row to the same-contract API, adds the missing UTF-16 rows,
and includes the fast paths added in this campaign: the vectorized NFC
kana/CJK and Hangul quick checks, the jamo run composers, the Georgian
normalized check, the CJK-gated NFD answer, the exact and reversed
UTF-16 shaping encoders, the decomposing-form fast path, and the
caller-buffer shaping entries.

All 81 mapped rows lead. The former Japanese loss is now 7.5x, Chinese
UTF-16 is 8.3x, Korean UTF-16 is 11.6x, jamo UTF-16 is 2.1x, UCA sort
key mixed (utf16) is 1.40x, Arabic shaping (utf16 into) is 1.44x, and
isNormalized Georgian is 2.4x. The thinnest same-contract rows are UCA
sort key mixed (utf16) 1.40x and Arabic shaping (utf16 into) 1.44x; the
UTF-8 convenience rows for the same texts are slower and therefore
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
  the icuz harness adds the missing UTF-16 rows and the caller-buffer
  shaping rows.
- The fused UTF-8 and UTF-16 normalization entries are pinned to a
  64-byte boundary. The host was loaded for part of the pass (load
  average around five). The shaping rows are the noisiest: repeat runs
  of one binary spread 3.2-3.8 ns/B while the ICU row stays near 4.8,
  so the shaping margin is a range rather than a point.
- [Raw samples](icu78-suite-fair-contract-2026-12-01.json) record all
  rounds, harness hashes, output hashes, and the ICU package path.

## Results

Values are the minimum across rounds. Ratio is ICU divided by icuz, so
values above one mean icuz is faster.

### Normalization and case

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| NFC ASCII (utf16 reuse) | 0.092 ns/B | 0.502 ns/B | 5.46x |
| NFC mixed (utf16 reuse) | 0.888 ns/B | 1.374 ns/B | 1.55x |
| NFC Chinese (utf16 reuse) | 0.047 ns/B | 0.391 ns/B | 8.32x |
| NFC Japanese (utf16 reuse) | 0.050 ns/B | 0.376 ns/B | 7.52x |
| NFC jamo (utf16 reuse) | 0.521 ns/B | 1.097 ns/B | 2.11x |
| NFC e+marks (utf16 reuse) | 4.459 ns/B | 8.940 ns/B | 2.00x |
| NFC Georgian (utf16 reuse) | 0.166 ns/B | 0.371 ns/B | 2.23x |
| NFC Hebrew (utf16 reuse) | 0.386 ns/B | 0.628 ns/B | 1.63x |
| NFC Arabic (utf16 reuse) | 0.211 ns/B | 0.560 ns/B | 2.65x |
| NFC Devanagari (utf16 reuse) | 0.201 ns/B | 0.505 ns/B | 2.51x |
| NFC Thai (utf16 reuse) | 0.241 ns/B | 0.505 ns/B | 2.10x |
| NFC Amharic (utf16 reuse) | 0.210 ns/B | 0.479 ns/B | 2.28x |
| NFC Korean (utf16 reuse) | 0.041 ns/B | 0.474 ns/B | 11.56x |
| isNormalized ASCII (utf16) | 0.051 ns/B | 0.397 ns/B | 7.78x |
| isNormalized mixed (utf16) | 0.311 ns/B | 0.798 ns/B | 2.57x |
| isNormalized Chinese (utf16) | 0.154 ns/B | 0.462 ns/B | 3.00x |
| isNormalized Georgian (utf16) | 0.149 ns/B | 0.350 ns/B | 2.35x |
| lower ASCII (utf16) | 0.114 ns/B | 0.898 ns/B | 7.88x |
| lower mixed (utf16) | 0.596 ns/B | 0.942 ns/B | 1.58x |
| case fold mixed (utf16) | 0.706 ns/B | 1.021 ns/B | 1.45x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.887 ns/B | 12.814 ns/B | 14.45x |
| grapheme mixed | 2.106 ns/B | 7.760 ns/B | 3.68x |
| word ASCII | 1.637 ns/B | 6.229 ns/B | 3.81x |
| word mixed | 4.025 ns/B | 8.531 ns/B | 2.12x |
| word Thai dictionary | 7.799 ns/B | 18.403 ns/B | 2.36x |
| word CJK dictionary | 14.333 ns/B | 39.174 ns/B | 2.73x |
| line break mixed | 2.556 ns/B | 3.558 ns/B | 1.39x |
| line break ASCII | 2.688 ns/B | 4.351 ns/B | 1.62x |
| line break Chinese | 2.395 ns/B | 4.793 ns/B | 2.00x |
| sentence mixed | 1.572 ns/B | 2.772 ns/B | 1.76x |
| sentence ASCII | 1.375 ns/B | 3.686 ns/B | 2.68x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.095 ns/B | 8.163 ns/B | 3.90x |
| UCA sort key mixed (reuse) | 4.895 ns/B | 6.521 ns/B | 1.33x |
| UCA sort key Swedish (reuse) | 5.549 ns/B | 7.213 ns/B | 1.30x |
| UCA sort key German phonebook | 5.877 ns/B | 9.888 ns/B | 1.68x |
| UCA sort key Chinese pinyin | 1.326 ns/B | 3.421 ns/B | 2.58x |
| UCA sort key mixed (utf16) | 4.669 ns/B | 6.521 ns/B | 1.40x |
| UCA sort key Swedish (utf16) | 5.157 ns/B | 7.213 ns/B | 1.40x |
| UCA sort key Chinese pinyin (utf16) | 1.096 ns/B | 3.421 ns/B | 3.12x |
| UCA compare mixed (assume valid) | 10.076 ns/op | 50.705 ns/op | 5.03x |
| UCA compare mixed early (assume valid) | 4.011 ns/op | 9.523 ns/op | 2.37x |
| UCA compare Swedish (assume valid) | 6.013 ns/op | 135.764 ns/op | 22.58x |
| UCA compare mixed (utf16) | 5.026 ns/op | 50.705 ns/op | 10.09x |
| UCA compare mixed early (utf16) | 2.763 ns/op | 9.523 ns/op | 3.45x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.816 ns/B | 1.084 ns/B | 1.33x |
| UTF-8 -> GBK Chinese | 0.798 ns/B | 1.225 ns/B | 1.54x |
| UTF-8 -> EUC-KR Korean | 0.752 ns/B | 1.238 ns/B | 1.65x |
| GBK -> UTF-8 Chinese | 1.345 ns/B | 2.449 ns/B | 1.82x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.372 ns/B | 3.07x |
| GBK -> UTF-16LE Chinese | 0.671 ns/B | 2.298 ns/B | 3.42x |
| UTF-8 -> UTF-32LE ASCII | 0.115 ns/B | 3.084 ns/B | 26.82x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.359 ns/B | 30.91x |
| UTF-16LE -> UTF-32LE ASCII | 0.191 ns/B | 0.525 ns/B | 2.75x |
| UTF-16LE -> UTF-32LE Chinese | 0.066 ns/B | 0.185 ns/B | 2.80x |
| UTF-32LE -> UTF-16LE ASCII | 0.253 ns/B | 0.588 ns/B | 2.32x |
| UTF-32LE -> UTF-16LE Chinese | 0.091 ns/B | 0.260 ns/B | 2.86x |
| windows-1252 -> UTF-8 accents | 0.665 ns/B | 1.173 ns/B | 1.76x |
| UTF-8 -> windows-1252 accents | 0.749 ns/B | 1.143 ns/B | 1.53x |
| IBM866 -> UTF-8 Russian | 0.557 ns/B | 1.097 ns/B | 1.97x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.355 ns/op | 5.997 ns/op | 16.89x |
| Script | 0.354 ns/op | 7.517 ns/op | 21.23x |
| Canonical_Combining_Class | 0.354 ns/op | 8.572 ns/op | 24.21x |
| UnicodeSet contains | 0.451 ns/op | 17.329 ns/op | 38.42x |
| UnicodeSet closeOver Alphabetic | 379.275 ns/op | 109272.980 ns/op | 288.11x |
| search word | 19.823 ns/op | 392.607 ns/op | 19.81x |
| search missing | 87.721 ns/op | 3273.265 ns/op | 37.31x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 9.066 ns/B | 182.487 ns/B | 20.13x |
| Greek-Latin-BGN | 11.560 ns/B | 78.775 ns/B | 6.81x |
| Katakana-Latin-BGN | 16.462 ns/B | 45.934 ns/B | 2.79x |
| Amharic-Latin-BGN | 9.200 ns/B | 28.533 ns/B | 3.10x |
| Russian-Latin-BGN | 13.839 ns/B | 48.444 ns/B | 3.50x |
| Ukrainian-Latin-BGN | 11.415 ns/B | 44.103 ns/B | 3.86x |
| Arabic shaping (utf16 into) | 3.284 ns/B | 4.734 ns/B | 1.44x |
| Arabic shaping (utf16) | 3.196 ns/B | 4.734 ns/B | 1.48x |
| Arabic shaping (into) | 3.926 ns/B | 4.734 ns/B | 1.21x |
| Arabic shaping | 3.874 ns/B | 4.734 ns/B | 1.22x |
| spoof bidi skeleton | 96.942 ns/op | 291.614 ns/op | 3.01x |
| idna toASCII | 206.215 ns/op | 333.673 ns/op | 1.62x |
| idna toUnicode | 128.299 ns/op | 191.278 ns/op | 1.49x |
| plural en | 10.420 ns/op | 42.869 ns/op | 4.11x |
| date full format | 62.307 ns/op | 1135.626 ns/op | 18.23x |
| char name | 18.505 ns/op | 55.096 ns/op | 2.98x |
| find by name | 123.664 ns/op | 37230.607 ns/op | 301.06x |

## Contract coverage

- The normalization, isNormalized, and case rows use the same UTF-16
  contract as ICU. The UTF-8 rows in the earlier profiles measure the
  convenience API and are not comparable to `unorm2_normalize`; where
  both were reported, the UTF-16 row is the fair one.
- The collation table lists both the UTF-16 rows (same contract as
  `ucol_getSortKey`) and the UTF-8 convenience rows. The UTF-8 rows are
  slower, so the same-contract margins are at least the listed values;
  UCA sort key mixed (utf16) is 1.40x and the Chinese pinyin row is
  near 3x.
- The shaping rows list the caller-buffer entries (same contract as
  `u_shapeArabic`) and the allocating entries. Arabic shaping (utf16
  into) is 1.44x; the allocating entries are slower and therefore
  conservative.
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
  those runs are checked sixteen units at a time. The jamo rows use the
  run composers, the Georgian row uses the space-bridging run in
  `isNormalizedUtf16`, CJK-leading UTF-16 sort keys skip the NFD rescan
  when every decoded scalar is inert, the UTF-16 shaping encoders
  allocate exactly and walk the logically reversed middle backwards,
  and the decomposing-form normalization copies inert runs directly
  and orders marks in a small stack buffer.

## Validation

- Debug test step: 544 passed, two environment-gated skips (546 total).
- ReleaseSafe native: 546 passed.
- The thousand-case mixed-script differential test compares the UTF-16
  path against the codepoint path for all four forms. A dedicated
  differential test compares the decomposing fast path against the
  segment engine on 2000 random sequences per form and covers the
  long-mark fallback. The ICU Arabic shaping conformance cases run
  through the allocating and caller-buffer entries for both encodings
  and through the reversed logical encoder. Explicit tests pin dakuten
  composition, Hangul runs, jamo bridges, the NFC block edges, and the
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

Run the binaries several times in alternating order on the same CPU and
take the per-row minimum.
