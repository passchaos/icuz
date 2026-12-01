# Thin-margin variants, 2026-12-01

After the [Hangul jamo run composer](jamo-run-composer-2026-12-01.md) and
the [ICU 78.3 re-profile](icu78-suite-validation-2026-12-01.md), the
thinnest rows are NFC Japanese (reuse) 1.16x, Arabic shaping 1.16x, and
UCA sort key mixed (reuse) 1.17x. The three UTF-16 sparse reuse rows
remain 3-5% behind simdutf. This note records the variants measured in
this pass and the evidence that rejected them, so they are not retried.

## Arabic shaping exact-size encode

`shapeArabicAlloc` encodes into the 8 KiB stack arena and then copies
the result into one caller allocation. Replacing that with an exact-size
allocation written directly (a length pre-pass, then one encode) removes
the arena allocation and the final copy.

Measured on the focused shape harness, which uses the same two texts as
the suite:

| Variant | ns/B |
|---|---:|
| Baseline (arena encode + `dupe`) | 3.82-3.95 |
| Exact-size encode | 3.99-4.05 |
| Exact-size with split tail | 4.05-4.09 |

The length pre-pass and the exact-tail handling cost more than the arena
bump allocation plus the roughly 150-byte copy. Rejected.

The profile also bounds the remaining pieces: `shapeUnicode` is about
55% of the row, the encoder about 9%, the final copy about 3%, the two
space inversions about 4%, and the allocator about 7%. No single piece
leaves room for a large change.

## NFC Japanese kana path

The source-line profile puts `kanaInertAt` (the lead/continuation
checks plus the 64-bit inert mask) at about 44% of the row and the
two-ideograph loop at about 23%. Two cheaper kana checks were tried:

| Variant | ns/B | Change |
|---|---:|---:|
| Baseline focused harness | 0.334-0.385 | - |
| Byte-table lookup (192 B per form) | 0.372-0.411 | 7-11% slower |
| Skip the duplicated first-kana check | 0.353-0.356 | 3-5% slower |

The byte table trades a variable shift for a larger address computation
and load, and the skip adds a `cursor == index` branch and changes the
loop shape for one saved check per run. Both lose. The row already runs
at roughly 1.6 cycles per scalar; further gains need a merged
kana/ideograph scanner rather than a cheaper single check.

## UTF-16 sparse burst writer

A reuse-only driver over the `mixed-sparse-65536` corpus profiles the
burst scalar and surrogate-pair paths as dominant, not the 64-unit ASCII
copier. The two- and three-byte width branch is well predicted even
though the corpus mixes widths randomly.

| Variant | ns/op | Change |
|---|---:|---:|
| Baseline driver | 6803-6846 | - |
| Branchless two/three-byte BMP writer | 7619-7645 | 12% slower |
| `@intCast` instead of `@truncate` for the ASCII store | 6820-6840 | neutral |

The branchless writer's arithmetic select costs more than the predicted
branch, and the truncation form compiles to the same store sequence.
Both rejected. This matches the earlier rejections recorded in the
[sixteen-unit BMP profile](utf-bmp-16unit-2026-11-27.md): the burst cost
is the scalar/pair work itself, not a removable branch or mask.

## UCA sort key mixed normalization

The UTF-8 sort-key decoder computed an NFD quick check but discarded it
whenever a two- or four-byte scalar appeared, so the mixed text paid a
second full scan in `isNormalizedCodepoints`. Feeding those scalars into
the fused tracker and reusing the segment engine's decomposition
(`feedParts`) avoids both the second scan and a duplicate
`decomposeInto`.

Focused collation harness (same text as the suite):

| Metric | Baseline | Variant |
|---|---:|---:|
| ns/B (minimum) | 5.05 | 4.93 |
| Retired instructions | 1.083 B | 1.026 B |

That is 5.2% fewer instructions and about 2.4% less time in the focused
harness. The full suite disagrees:

| Configuration | UCA mixed (reuse) | UCA ASCII (reuse) |
|---|---:|---:|
| Variant, no alignment | -3.5% | -0.5% |
| NFD feed only, no alignment | -4.6% | -0.5% |
| `align(64)` on `appendElementsSlow` | +1.6% | -2.5% |
| plus `appendRootLevelsFusedStrength` aligned | +3.1% | -4.3% |
| plus `appendLatinSortKey` aligned | -0.9% | -3.3% |

The sign flips with code placement while the instruction count does not.
The measured effect is inside the project's ten-percent parity band, so
this is not recorded as a win. Rejected until a layout-stable form or a
larger algorithmic change exists.

## Method notes

- Focused harnesses compile the Unicode module directly
  (`zig build-exe -O ReleaseFast -Municode=src/unicode/root.zig`) with
  the same texts as the suite. Full-suite rows use
  `zig build bench-build`. The sparse driver is a reuse-only harness
  that embeds the `mixed-sparse-65536` corpus.
- A/B runs alternate the two binaries on CPU 4 and report the minimum;
  the host load average was around eight for part of the pass, so small
  differences are treated as parity.
- The shape and collation profiles were taken with `perf record` at
  20 kHz on the focused binaries; the sparse profile uses the same
  event on the reuse-only driver.

## Second pass: sort-key and sparse variants

- **Unified NFD tracker in the UTF-16 sort key decode.** Tracking the
  NFD answer for every leading scalar (inert run, decomposable, or
  combining sequence) replaced the full `isNormalizedCodepoints` scan
  for non-CJK-leading text, but measured 2% slower on UCA mixed
  (utf16) and 5% slower on Swedish: the tracker's per-scalar checks
  serialize with the decode, while the separate scan runs as a tight
  loop. The committed CJK-gated variant only checks CJK-leading text
  and keeps the plain decode loop for the rest.
- **Flat `bmpInert` bitmap in the code-point normalization run scan.**
  Replacing the page-slot inert test with the flat bitmap measured
  2-4% slower across the sort-key rows. The all-inert pages return
  from the page lookup after one load, so the bitmap's shift-and-test
  does not win and its 8 KiB table adds cache pressure.
- **`sparseRun` continuing through bursts.** Removing the
  `count < 32` return let `sparseRun` keep the whole buffer instead of
  handing each burst back to `general`, but the dense-to-sparse reuse
  rows regressed about 5%: `general`'s vectorized two/three/four-byte
  burst checks are faster than the scalar burst path even when the
  burst widths are mixed.

## Third pass: sort-key and shaping refinements

- **Leading-sample NFD proof in the UTF-16 sort key decode.** Sampling
  the first sixteen decoded scalars for a canonical decomposition
  (`quickCheck(.nfd) == .no`) proves the text is not NFD and skips the
  full `isNormalizedCodepoints` scan. Measured about 1% on UCA mixed
  (utf16): the scan is already cheap because only the few non-inert
  scalars reach the quick check, and the sample's table lookups cost
  nearly as much.
- **Vector widening in the UTF-16 sort key decode.** Widening eight
  non-surrogate units at a time with a vector store, resuming the
  iterator at the first surrogate window, measured 1% slower on the
  focused sort-key harness. The scalar iterator is not the bottleneck
  and the per-window surrogate probe offsets the wider copy.
- **Deferred compaction for the reversed UTF-16 encoder.** Counting the
  lam-alef sentinels in the shaping loop, skipping the compaction pass,
  and skipping the sentinels in the reversed encoder measured 10-15%
  slower despite removing a vector pass. The per-scalar sentinel branch
  and the runtime deferral condition cost more than the pass, and a
  prototype that merely skipped the compaction without skipping the
  sentinels showed only a noisy 2-5%.
- **Shuffle-based low-byte store in the UTF-16 ASCII copier.** Selecting
  the low byte of each unit with a shuffle instead of a truncating pack
  measured 0.2-0.7% on the sparse rows and 0.7% on ASCII-4096, inside
  the noise band; the compiler already emits the same store shape.
- **Static aligned caller buffer in the shaping benchmark.** Replacing
  the heap-backed caller buffer with a 64-byte-aligned static buffer did
  not reduce the 3.1-3.8 ns/B spread of the UTF-16 shaping rows, so the
  remaining variance is environmental rather than heap placement.
