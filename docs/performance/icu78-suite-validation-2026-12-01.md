# Latest-release ICU 78.3 suite validation, 2026-12-01

> Contract note: ICU's `unorm2` rows take UTF-16 input. The fair icuz
> counterparts are the UTF-16 normalization APIs; the normalization rows
> below that use the UTF-8 convenience API are superseded by the
> [fair-contract re-profile](icu78-suite-fair-contract-2026-12-01.md).

This profile re-runs the fair-comparison microbenchmarks at commit
`5b16c84` against ICU 78.3, after the
[Hangul jamo run composer](jamo-run-composer-2026-12-01.md). icuz leads
all 81 mapped rows; the thinnest margin is NFC Japanese (reuse) at
1.16x. The jamo row moves from 1.18x to 1.32x, so the closest rows are
now NFC Japanese (reuse), Arabic shaping, and UCA sort key mixed
(reuse). The UTF-16→UTF-8 strict conversion rows remain the only
measured gaps against any external library; they are tracked separately
in the [sixteen-unit BMP profile](utf-bmp-16unit-2026-11-27.md) and are
not part of this suite.

## Method

- Intel Core i9-13900K, logical CPU 4, Linux x86-64. icuz built with
  `zig build bench-build` (ReleaseFast), unstripped like the ICU 78.3
  suite. ICU 78.3 built from the conda-forge package
  `icu-78.3-h33c6efd_0` with GCC 13 `-O2 -std=c++17`.
- Three alternating rounds of each binary; every row reports the minimum
  across rounds for the same row name and unit. Both harnesses generate
  identical inputs, as described in
  [`docs/benchmarks.md`](../benchmarks.md). The harness sources are
  byte-identical to the previous profile: `bench/bench.zig`
  `5a3815ef...` and `bench/icu_bench.cpp` `6baac05f...`.
- The fused UTF-8 normalization entry is pinned to a 64-byte boundary so
  unrelated code growth cannot re-roll its hot loop layout.
- Rows where the two harnesses use different contracts are excluded:
  allocation-versus-caller-buffer rows listed under "Rows that need
  care", and the regular-expression scan rows whose icuz unit is
  `us/scan` while the ICU harness reports `ns/op`.
- The host was loaded during this run (load average around eight), so
  differences below roughly ten percent are treated as parity. The
  thinnest rows should be re-measured on an idle machine before being
  quoted as durable rankings. The jamo row is backed by the six-round
  interleaved A/B in its own profile.
- [Raw samples](icu78-suite-validation-2026-12-01.json) record all three
  rounds for both binaries, harness hashes, output hashes, and the ICU
  package path.

## Results

Values are the minimum across rounds. Ratio is ICU divided by icuz, so
values above one mean icuz is faster.

### Normalization and case

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| NFC ASCII | 0.061 ns/B | 0.494 ns/B | 8.10x |
| NFC mixed (reuse) | 0.988 ns/B | 1.373 ns/B | 1.39x |
| NFC Japanese (reuse) | 0.324 ns/B | 0.375 ns/B | 1.16x |
| NFC jamo (reuse) | 0.825 ns/B | 1.089 ns/B | 1.32x |
| NFC e+marks (reuse) | 4.523 ns/B | 8.925 ns/B | 1.97x |
| NFC Georgian | 0.242 ns/B | 0.392 ns/B | 1.62x |
| NFC Georgian (utf16 reuse) | 0.168 ns/B | 0.392 ns/B | 2.33x |
| NFC Hebrew (utf16 reuse) | 0.378 ns/B | 0.623 ns/B | 1.65x |
| NFC Arabic (utf16 reuse) | 0.221 ns/B | 0.558 ns/B | 2.52x |
| NFC Devanagari (utf16 reuse) | 0.260 ns/B | 0.517 ns/B | 1.99x |
| NFC Thai (utf16 reuse) | 0.293 ns/B | 0.526 ns/B | 1.80x |
| NFC Amharic (utf16 reuse) | 0.248 ns/B | 0.519 ns/B | 2.09x |
| NFC Korean (utf16 reuse) | 0.402 ns/B | 0.501 ns/B | 1.25x |
| isNormalized ASCII | 0.037 ns/B | 0.398 ns/B | 10.76x |
| isNormalized mixed (utf16) | 0.284 ns/B | 0.816 ns/B | 2.87x |
| isNormalized Chinese | 0.186 ns/B | 0.466 ns/B | 2.51x |
| isNormalized Georgian | 0.231 ns/B | 0.349 ns/B | 1.51x |
| lower ASCII (utf16) | 0.114 ns/B | 0.901 ns/B | 7.90x |
| lower mixed (utf16) | 0.597 ns/B | 0.947 ns/B | 1.59x |
| case fold mixed (utf16) | 0.703 ns/B | 1.031 ns/B | 1.47x |

### Segmentation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| grapheme ASCII | 0.916 ns/B | 13.071 ns/B | 14.27x |
| grapheme mixed | 2.109 ns/B | 7.673 ns/B | 3.64x |
| word ASCII | 1.636 ns/B | 6.281 ns/B | 3.84x |
| word mixed | 4.027 ns/B | 8.521 ns/B | 2.12x |
| word Thai dictionary | 7.829 ns/B | 18.255 ns/B | 2.33x |
| word CJK dictionary | 14.382 ns/B | 39.223 ns/B | 2.73x |
| line break mixed | 2.599 ns/B | 3.558 ns/B | 1.37x |
| line break ASCII | 2.701 ns/B | 4.339 ns/B | 1.61x |
| line break Chinese | 2.391 ns/B | 4.805 ns/B | 2.01x |
| sentence mixed | 1.595 ns/B | 2.779 ns/B | 1.74x |
| sentence ASCII | 1.391 ns/B | 3.677 ns/B | 2.64x |

### Collation

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.131 ns/B | 8.178 ns/B | 3.84x |
| UCA sort key mixed (reuse) | 5.509 ns/B | 6.420 ns/B | 1.17x |
| UCA sort key Swedish (reuse) | 5.479 ns/B | 7.246 ns/B | 1.32x |
| UCA sort key German phonebook | 5.768 ns/B | 9.811 ns/B | 1.70x |
| UCA sort key Chinese pinyin | 1.373 ns/B | 3.487 ns/B | 2.54x |
| UCA sort key mixed (utf16) | 5.259 ns/B | 6.420 ns/B | 1.22x |
| UCA sort key Swedish (utf16) | 5.159 ns/B | 7.246 ns/B | 1.40x |
| UCA sort key Chinese pinyin (utf16) | 1.395 ns/B | 3.487 ns/B | 2.50x |
| UCA compare mixed (assume valid) | 11.025 ns/op | 50.955 ns/op | 4.62x |
| UCA compare mixed early (assume valid) | 4.020 ns/op | 9.290 ns/op | 2.31x |
| UCA compare Swedish (assume valid) | 6.014 ns/op | 135.826 ns/op | 22.58x |
| UCA compare mixed (utf16) | 5.013 ns/op | 50.955 ns/op | 10.16x |
| UCA compare mixed early (utf16) | 2.758 ns/op | 9.290 ns/op | 3.37x |

### Charset conversion

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| UTF-8 -> Shift_JIS Japanese | 0.818 ns/B | 1.078 ns/B | 1.32x |
| UTF-8 -> GBK Chinese | 0.798 ns/B | 1.222 ns/B | 1.53x |
| UTF-8 -> EUC-KR Korean | 0.756 ns/B | 1.240 ns/B | 1.64x |
| GBK -> UTF-8 Chinese | 1.343 ns/B | 2.439 ns/B | 1.82x |
| UTF-16LE -> UTF-8 Chinese | 0.121 ns/B | 0.370 ns/B | 3.06x |
| GBK -> UTF-16LE Chinese | 0.675 ns/B | 2.308 ns/B | 3.42x |
| UTF-8 -> UTF-32LE ASCII | 0.118 ns/B | 3.082 ns/B | 26.12x |
| UTF-32LE -> UTF-8 ASCII | 0.141 ns/B | 4.338 ns/B | 30.77x |
| UTF-16LE -> UTF-32LE ASCII | 0.181 ns/B | 0.525 ns/B | 2.90x |
| UTF-16LE -> UTF-32LE Chinese | 0.065 ns/B | 0.179 ns/B | 2.75x |
| UTF-32LE -> UTF-16LE ASCII | 0.252 ns/B | 0.589 ns/B | 2.34x |
| UTF-32LE -> UTF-16LE Chinese | 0.093 ns/B | 0.267 ns/B | 2.87x |
| windows-1252 -> UTF-8 accents | 0.645 ns/B | 1.170 ns/B | 1.81x |
| UTF-8 -> windows-1252 accents | 0.761 ns/B | 1.135 ns/B | 1.49x |
| IBM866 -> UTF-8 Russian | 0.541 ns/B | 1.092 ns/B | 2.02x |

### Properties, sets, and search

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| General_Category | 0.355 ns/op | 6.019 ns/op | 16.95x |
| Script | 0.355 ns/op | 7.537 ns/op | 21.23x |
| Canonical_Combining_Class | 0.355 ns/op | 8.617 ns/op | 24.27x |
| UnicodeSet contains | 0.451 ns/op | 17.398 ns/op | 38.58x |
| UnicodeSet closeOver Alphabetic | 387.215 ns/op | 109916.490 ns/op | 283.86x |
| search word | 22.184 ns/op | 388.792 ns/op | 17.53x |
| search missing | 123.062 ns/op | 3301.981 ns/op | 26.83x |

### Transliteration, shaping, and formatting

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| Latin-ASCII Swedish | 8.662 ns/B | 182.360 ns/B | 21.05x |
| Greek-Latin-BGN | 12.133 ns/B | 78.641 ns/B | 6.48x |
| Katakana-Latin-BGN | 16.462 ns/B | 45.749 ns/B | 2.78x |
| Amharic-Latin-BGN | 10.077 ns/B | 28.280 ns/B | 2.81x |
| Russian-Latin-BGN | 13.901 ns/B | 48.395 ns/B | 3.48x |
| Ukrainian-Latin-BGN | 11.663 ns/B | 43.883 ns/B | 3.76x |
| Arabic shaping | 4.055 ns/B | 4.704 ns/B | 1.16x |
| Arabic shaping (utf16) | 3.597 ns/B | 4.704 ns/B | 1.31x |
| spoof bidi skeleton | 96.755 ns/op | 290.572 ns/op | 3.00x |
| idna toASCII | 206.667 ns/op | 332.886 ns/op | 1.61x |
| idna toUnicode | 126.959 ns/op | 191.859 ns/op | 1.51x |
| plural en | 10.297 ns/op | 43.618 ns/op | 4.24x |
| date full format | 62.717 ns/op | 1139.491 ns/op | 18.17x |
| char name | 18.519 ns/op | 54.699 ns/op | 2.95x |
| find by name | 125.586 ns/op | 37212.676 ns/op | 296.31x |

## Thinnest margins

| Benchmark | icuz | ICU 78.3 | Ratio |
|---|---:|---:|---:|
| NFC Japanese (reuse) | 0.324 ns/B | 0.375 ns/B | 1.16x |
| Arabic shaping | 4.055 ns/B | 4.704 ns/B | 1.16x |
| UCA sort key mixed (reuse) | 5.509 ns/B | 6.420 ns/B | 1.17x |
| UCA sort key mixed (utf16) | 5.259 ns/B | 6.420 ns/B | 1.22x |
| NFC Korean (utf16 reuse) | 0.402 ns/B | 0.501 ns/B | 1.25x |
| Arabic shaping (utf16) | 3.597 ns/B | 4.704 ns/B | 1.31x |
| UTF-8 -> Shift_JIS Japanese | 0.818 ns/B | 1.078 ns/B | 1.32x |
| NFC jamo (reuse) | 0.825 ns/B | 1.089 ns/B | 1.32x |
| UCA sort key Swedish (reuse) | 5.479 ns/B | 7.246 ns/B | 1.32x |
| line break mixed | 2.599 ns/B | 3.558 ns/B | 1.37x |
| NFC mixed (reuse) | 0.988 ns/B | 1.373 ns/B | 1.39x |
| UCA sort key Swedish (utf16) | 5.159 ns/B | 7.246 ns/B | 1.40x |

NFC jamo (reuse) was 1.18x in the previous profile and is 1.32x here,
matching the 0.825 ns/B current value recorded in the jamo profile. The
Japanese row is unchanged at 0.324 versus 0.375 ns/B. Arabic shaping and
UCA sort key mixed moved from 1.18x and 1.19x to 1.16x and 1.17x
respectively; both icuz values are within one percent of the previous
profile while the ICU 78.3 minima moved slightly, which the loaded host
and ICU run-to-run variance explain. No row changed side.

## Layout note

The jamo composer changes the code size after `normalizeFused`, which
shifts the allocation-returning bench helpers. NFC ASCII and NFC mixed
allocation moved within the layout band while the reuse rows keep their
helper addresses; the library's ASCII scan is byte-identical at the same
address. The [jamo profile](jamo-run-composer-2026-12-01.md) records the
six-round A/B and the rejected alignment variants.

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
take the per-row minimum. Each binary finishes the suite in well under a
minute on this machine.

## Validation

- Debug test step: 542 passed, two environment-gated skips (544 total).
- ReleaseSafe native: 544 passed.
- aarch64-linux ReleaseSafe: 542 passed, two skips.
- powerpc64-linux ReleaseSafe compiles; the 33 runtime failures on
  big-endian qemu are identical at the parent revision.
- `zig fmt --check` is clean.
