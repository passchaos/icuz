# Hangul jamo run composer, 2026-12-01

NFC jamo (reuse) was the thinnest normalization margin in the
[ICU 78.3 profile](icu78-suite-validation-2026-11-27.md) at 1.18x. The
fused UTF-8 scan composed each L V (T) group with one
`addManyAsSlice` per syllable and an `appendBytes` for each short ASCII
bridge. Reserving the worst-case output once and writing syllables and
bridges into the spare capacity, from an out-of-line helper, lowers the
row to 0.825 ns/B and raises the same-session ICU 78.3 margin to 1.33x.
NFC jamo allocation falls 1.141 to 1.063 ns/B and the Korean reuse rows
move 1-2% in icuz's favor. The controls stay inside the project's
layout-noise band.

## Method

- Intel Core i9-13900K, logical CPU 4, Linux x86-64; Zig 0.16.0
  ReleaseFast, `zig build bench-build`, unstripped like the ICU 78.3
  suite. Both binaries were built from the same worktree and the same
  `build.zig`; only `src/unicode/normalization/root.zig` differs
  (`b2583e1` versus this change).
- Six alternating full-suite rounds: rounds 1-3 run head then current,
  rounds 4-6 run current then head. Each row reports the minimum across
  the six rounds for the same row name and unit.
- ICU 78.3 is the conda-forge package `icu-78.3-h33c6efd_0` rebuilt with
  g++ 13 `-O2 -std=c++17`; three rounds on the same CPU, minimum per
  row. Inputs are unchanged because `bench/bench.zig` is untouched.
- The harness is layout-sensitive: the out-of-line helper changes the
  address of code after `normalizeFused`. The allocation-returning bench
  helpers moved (`bench.benchNormalization` 0x5354990 to 0x5354320), and
  NFC ASCII and NFC mixed allocation moved 5-10% while the library's
  ASCII scan is byte-identical at the same address. The reuse helpers
  keep their addresses; NFC mixed (reuse) moved 4%, inside
  `normalizeFused`'s shifted blocks, and is treated as layout noise. An
  experiment that made `asciiRunEnd` `noinline` to pin the scan was
  rejected: it cost another 9% on mixed reuse and 8% on Georgian from
  the per-call overhead.
- [Raw samples](jamo-run-composer-2026-12-01.json) record all six icuz
  rounds, all three ICU rounds, binary hashes, and log hashes.

## Implementation and bounds

`composeJamoRun` receives the offset of the first L jamo, the offset one
past the first composed group, and the first syllable. It reserves
`text.len - start` bytes of output capacity once and then writes each
three-byte syllable and each bridge byte into `unusedCapacitySlice()`.
The reservation is a worst-case bound, not an estimate: every syllable
consumes at least three input bytes, every bridge byte is copied one to
one, and the first group is consumed before the helper is entered, so
the bytes written never exceed the bytes consumed. No allocation
happens inside the loop, so the spare slice stays valid for the whole
run, and the byte order is unchanged (syllable, bridge, syllable, ...).

The helper is `noinline` so `normalizeFusedInto`'s hot blocks keep
their layout. The composed-syllable path still runs only when the
previous input class is zero, so a preceding mark keeps the generic
ordering path.

## Results

Values are ns/B, minimum across six icuz rounds and three ICU rounds.
Paired gain is the head/current ratio within the same round, which
ranges from 1.10x to 1.27x because the head samples spread from 0.909
to 1.049 while every current sample stays at 0.825-0.827.

| Benchmark | Head | Current | Paired gain | ICU 78.3 | Current vs ICU |
|---|---:|---:|---:|---:|---:|
| NFC jamo (reuse) | 0.909 | 0.825 | 1.10-1.27x | 1.096 | 1.33x |
| NFC jamo | 1.141 | 1.063 | 1.07x | - | - |
| NFC Korean (reuse) | 0.621 | 0.610 | 1.02x | - | - |
| NFC Korean (utf16 reuse) | 0.400 | 0.395 | 1.01x | 0.473 | 1.20x |
| NFC Japanese (reuse) | 0.317 | 0.320 | 0.99x | 0.375 | 1.17x |
| NFC mixed (reuse) | 0.962 | 1.000 | 0.96x | 1.344 | 1.34x |
| NFC e+marks (reuse) | 4.434 | 4.428 | 1.00x | - | - |
| NFC Hebrew (utf16 reuse) | 0.378 | 0.377 | 1.00x | - | - |

NFC jamo (reuse) was 1.18x against ICU 78.3 in the previous profile; the
same-session ICU minimum is 1.096, so the new margin is 1.33x. The ICU
harness reports one jamo row, which maps to the icuz reuse row; the
allocation row has no ICU counterpart. The Korean, Japanese, and mixed
rows are unchanged in the harness and serve as controls.

## Validation

- Debug test step: 542 passed, two environment-gated skips (544 total).
- ReleaseSafe native: 544 passed.
- aarch64-linux ReleaseSafe: 542 passed, two skips.
- powerpc64-linux ReleaseSafe: compiles; the 33 runtime failures on
  big-endian qemu are identical at `b2583e1` (508 pass, 3 skip, 33 fail
  at both revisions), so they are pre-existing environment limitations
  in the shaping, case, and scalar-validation tests, not this change.
- `zig fmt --check` is clean.

## Reproduce

```sh
zig build bench-build
cp zig-out/bin/icuz-bench /tmp/bench-cur
git checkout b2583e1 -- src/unicode/normalization/root.zig
zig build bench-build
cp zig-out/bin/icuz-bench /tmp/bench-head
git checkout HEAD -- src/unicode/normalization/root.zig
for i in 1 2 3; do
  taskset -c 4 /tmp/bench-head > /tmp/full-head-$i.txt
  taskset -c 4 /tmp/bench-cur  > /tmp/full-cur-$i.txt
done
ICU=/home/passchaos/.cache/rattler/cache/bld/pkgs/icu-78.3-h33c6efd_0
g++ -O2 -std=c++17 -I$ICU/include -L$ICU/lib -Wl,-rpath,$ICU/lib \
  -o /tmp/icu_bench78 bench/icu_bench.cpp -licuuc -licui18n -licudata
for i in 1 2 3; do taskset -c 4 /tmp/icu_bench78 > /tmp/icu78-run-$i.txt; done
```

The current-source binary is built before the baseline checkout, so the
worktree must be clean afterwards. The profile JSON records the exact
sample values and hashes.
