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

## Fourth pass: sort-key decode and dispatch

The fair-contract profile left UCA sort key mixed (utf16) at 1.40x as
the thinnest collation row. This pass targeted that row with a focused
harness (`zig build bench-collation-build`) and then confirmed the kept
changes on the full suite (`zig build bench-build`).

### Kept

- **Bulk UTF-16 decode.** `utf16.decodeInto` widens eight non-surrogate
  units per iteration and leaves surrogate pairs and the tail to the
  scalar loop. The earlier rejected windowed variant resumed the
  iterator at every surrogate window; this loop consumes the whole
  remainder, so focused UCA mixed (utf16) fell 4.56 -> 4.24 ns/B (-7%).
- **Complex-entry fast path.** A side table caches the single-scalar
  entry of every `.complex` BMP scalar (the l contraction, the ß
  expansion, Arabic alef). The cached element is emitted directly when
  the following scalar cannot extend a contraction: no following
  scalar, a starter below U+0300 that is not a listed low-second
  contraction, or a unique single-scalar entry. Supplementary
  single-scalar entries take the same unique-entry check inline.
  Focused mixed improved about 1%.
- **Combined sink capacity check.** Both fused level sinks replaced the
  three per-element level checks with one
  `(primary_len | secondary_len | tertiary_len) < 2048` test. A level
  can only be full for pathological expansions, and the caller reruns
  the buffered path anyway. Focused mixed fell 4.19 -> 3.79 ns/B
  (-10%).
- **Out-of-line root fused emitter.** Inlining the changed
  `appendRootLevelsFusedStrength` body into
  `sortKeyCodepointsResolved` moved the tailored Latin and Chinese
  cached-run loops enough to swing UCA sort key Swedish (reuse) by
  -15% in the full-suite binary even though the focused Swedish rows
  improved. Marking the strength-specialized body `noinline` restores
  the full-suite rows while keeping the mixed win; the cost is one
  call per key.
- **Two-store NFD copy in the tailored Latin path.** One- and
  two-scalar decompositions were written with `@memcpy`, which is a
  call for eight bytes. Two stores per accented letter cut UCA sort
  key Swedish (reuse) by 5% and German phonebook by 3% in the full
  suite.
- **ASCII fast path in the shaping decode.** The UTF-16 shaping decode
  sent ASCII units (word spaces) through the general decoder and the
  presentation-form check. Appending them directly cut the focused
  UTF-16-into row by 3-4% and the allocating UTF-16 row by 5%; the
  UTF-8 shaping row is unaffected.
- **Fused tailored Latin level emission.** The tailored Latin fast path
  built a twelve-byte element buffer and rescanned it once per level; a
  fused sink now writes the three level arrays during the match loop,
  with the buffered scan kept as the overflow fallback. Full-suite
  Swedish (reuse) and Swedish improved about 2% and German stayed level;
  the focused harness showed a larger gain because its baseline binary
  sat in an unlucky layout. Keeping the path inlined matters: an
  out-of-line variant recovered the focused Swedish rows but cost the
  root Latin rows about nine percent.

Full-suite alternating A/B, base `228d086` against the final tree, min
of three rounds (ns/B):

| Row | Base | Final | Change |
|---|---:|---:|---:|
| UCA sort key mixed (utf16) | 4.272 | 3.802 | -11% |
| UCA sort key mixed (reuse) | 4.467 | 4.259 | -5% |
| UCA sort key Swedish (utf16) | 5.061 | 4.416 | -13% |
| UCA sort key Swedish (reuse) | 5.431 | 5.105 | -6% |
| UCA sort key Swedish | 5.522 | 5.199 | -6% |
| UCA sort key German phonebook | 5.609 | 5.444 | -3% |
| UCA sort key ASCII (reuse) | 2.133 | 2.120 | -1% |
| UCA sort key Chinese pinyin | 1.305 | 1.346 | +3% |

### Rejected

- **ASCII-first dispatch.** Routing ASCII through the compact
  `ascii_elements_table` before the root table measured parity
  (focused mixed 3.79 -> 3.83 ns/B). The direct table's ASCII region
  is already cache-resident, and the extra range test costs every
  non-ASCII scalar a branch.
- **Zero-weight-test elimination for direct entries.** A `.direct_full`
  kind plus `appendFull` sink methods removed the three zero tests per
  direct element but measured parity (focused mixed 3.73 vs 3.76
  ns/B). The tests are perfectly predicted and the weights are already
  in registers.
- **Flat BMP inert bitmap in the code-point normalization scan.**
  Re-confirmed the second-pass result: 2-4% slower (focused mixed
  3.79 -> 3.97 ns/B). The flat table's cache footprint costs more than
  the saved dependent load.
- **Eight-wide Arabic-block decode in shaping.** Widening runs of
  U+0600..U+07FF units in `decodeSource` measured 25-30% slower on the
  focused shaping row (3.2-3.3 -> 4.3-4.5 ns/B). The benchmark's Arabic
  runs are three to six units, so the vector probe never covers a full
  window and its setup is pure overhead.
- **Smaller complex fast table.** 1088 slots instead of 2048 changed
  nothing on either row; the Swedish swing was code placement, not
  table size.

## Fifth pass: shaping and conversion probes

After the fused tailored Latin emission, the thinnest same-contract rows
are Arabic shaping (utf16 into) and UCA sort key Swedish (reuse). The
following shaping and conversion variants were measured with the
focused harnesses and rejected.

- **u32-view decode stores in shaping.** Writing `decodeSource` through
  a `[]u32` view of the unused capacity removes the 16-bit plus zero-byte
  u21 store pair, but measured 4-10% slower on the focused UTF-16-into
  row. The list length update and the aliasing view cost more than the
  saved store.
- **u32-view presentation stores in `shapeUnicode`.** Replacing the u21
  stores with u32-view stores measured 5% slower even though the
  disassembly shows the split store as roughly six percent of the row.
- **Vectorized reversed UTF-16 encoder.** Widening eight reversed BMP
  scalars per iteration (u21 lanes and u32 lanes) measured 12-20% slower;
  the scalar backward loop is branch-cheap and the shuffle/narrow
  sequence did not pay for its setup.
- **Scalar copy for short NFD ASCII runs.** Replacing the run `@memcpy`
  with a scalar loop below sixteen scalars measured parity in the focused
  binary and 5-8% slower in the full suite (Swedish and German rows).
- **Run dispatcher before the width probes in UTF-16 to UTF-8.** Calling
  `mixed_runs.run` first for large remaining buffers left the sparse
  rows unchanged (mixed-sparse-65536 6807 vs 6803 ns) and regressed
  latin-4096 by 89% (464 -> 879 ns), because the specialized two-byte
  sixteen-wide probe is much faster than the mixed kernel for dense
  Latin text.

The remaining sparse gap to simdutf (about five percent on
mixed-sparse-65536 and mixed-dense-to-sparse-65536, parity at 4096
bytes) is size dependent: pure ASCII is 1.7x faster than simdutf and the
4096-byte sparse rows are at parity, so the difference is not the
per-burst dispatch cascade.

## Sixth pass: DBCS conversion

After the fifth pass the thinnest fair rows were UTF-8 to Shift_JIS
(1.34x), Arabic shaping, and UCA sort key Swedish (reuse). The charset
rows are measured with `convertAlloc`; adding a caller-buffer row showed
that allocation is not the gap (into and alloc differ by under two
percent), so the conversion loop itself was the target.

### Kept

- **Leading three-byte run kernel.** `convertUtf8ToDbcsFast` now calls an
  out-of-line kernel that decodes sixteen consecutive three-byte UTF-8
  sequences with `decodeThreeByteBlock` and encodes them, looping while
  blocks validate. The pair and single-scalar paths finish the remainder.
  Full-suite minima: UTF-8 to Shift_JIS 0.816 -> 0.639 ns/B (-22%), UTF-8
  to GBK 0.803 -> 0.534 (-33%), UTF-8 to EUC-KR unchanged (0.760 ->
  0.756). Out of line matters: the same block inlined into the hot loop
  left Korean 10-15% slower because the added code shifted the pair path.

### Rejected

- **In-loop block placement.** An inline sixteen-lane block before the
  pair path measured Shift_JIS -31% and GBK -5% but EUC-KR +10-15%;
  Korean prose never fills a block, so the regression was pure hot-loop
  code placement. Pre-checking sampled lead bytes did not recover it.
- **CJK lead specialization for the pair path.** Treating UTF-8 leads
  E3..E9 as always above U+0800 and outside the surrogate range saved a
  few compares but measured parity on Shift_JIS in the full suite and
  regressed the GBK row by five percent.

## Seventh pass: tailored Latin prose copy

After the full re-profile, UCA sort key Swedish (reuse) at 1.38x was the
thinnest listed collation row. The profile put the NFD normalizer at
about a quarter of the row, with a third of that inside `memcpy` calls
for the one- to six-scalar ASCII runs between accented letters.

### Kept

- **Vector-window NFD prose copy.** Short ASCII runs now copy as one
  32-byte window through four-byte slot views instead of a `memcpy`
  call; the excess slots are overwritten by the next write or sit past
  the final length. Full-suite minima: Swedish 5.56 -> 4.88 ns/B
  (-12%), Swedish (reuse) 5.50 -> 4.79 (-13%), German phonebook 6.30 ->
  5.32 (-16%), Swedish (utf16) 4.64 -> 4.09 (-12%), mixed (utf16)
  unchanged. The root Latin rows give back about five percent (their
  inlined normalizer shifted) but keep a 1.9x ICU margin.

### Rejected

- **Out-of-line NFD normalizer.** Marking `normalizeNfdLatinInto`
  `noinline` to stabilize the root rows left the root rows level and
  gave back two to five percent on the tailored rows, so the normalizer
  stays inline for the root path.

## Eighth pass: case fold and single-byte probes

After the re-profile the thinnest same-contract rows are case fold mixed
(utf16) 1.47x, UCA sort key Swedish (reuse) 1.52x, and Arabic shaping
(utf16 into) 1.55x. This pass added focused case and accents benchmarks
and probed those rows.

### Kept

- **Out-of-line UTF-16 fold body.** The fold instantiation of `mapInto`
  was inlined into `foldInto`, where its run scan shared placement with
  the simple bodies and the caller. A `noinline` wrapper moves only the
  fold body out, leaving the simple lower/upper mappings inline.
  Full-suite minima: case fold mixed (utf16) 0.707 -> 0.653 ns/B (-7.6%),
  lower mixed (utf16) unchanged at 0.592-0.597. Marking `mapInto` itself
  `noinline` helped fold the same amount but cost the lower row 3.8%,
  so the wrapper is fold-only.

### Rejected

- **Page-level fold-identity skip.** A 256-entry page table was meant to
  let the UTF-16 fold run scan skip a whole page with one test. The
  prototype produced an eightfold "speedup" by copying the rest of the
  string verbatim: page numbers come from scalar values, not buffer
  positions, so consecutive units do not share a page. The design is
  invalid, not merely slow. The mixed-script text was added to the
  UTF-16 case test so the run scan is covered by conformance.
- **Vector-window ASCII copy in the single-byte encoder.** Replacing the
  short-run `@memcpy` with one sixteen-byte window measured parity on
  the allocating row and twelve percent slower on the caller-buffer row.
- **Smaller `latin_nfd` table.** Packing the parts as three `u16`
  scalars (eight bytes per entry instead of twenty) measured -5.8% on
  the focused Swedish row but +4.5% on the full-suite Swedish (reuse)
  row, so the layout effect outweighs the smaller footprint.
- **Case fold identity-run copies.** A sixteen-byte vector window for
  short identity runs measured sixty percent slower on both the fold
  and lower rows in the focused binary; a scalar map for runs of four
  or fewer was level. The existing `appendSlice` copy stays.

## Ninth pass: two-byte UTF-8 run decode

The collation UTF-8 decode had run decoders for ASCII and three-byte
scalars but sent every two-byte scalar (Latin-1 and Extended prose,
Hebrew, Arabic) through the general packed decoder and its length
ladder.

### Kept

- **Two-byte run decoder.** C2..DF leads decode in a run with one
  continuation check, matching the existing ASCII and three-byte run
  decoders; the fused NFD quick check is marked incomplete after the
  run, as in the scalar path. Full-suite minima: Swedish 4.92 -> 4.56
  ns/B (-7.2%), German phonebook 5.37 -> 5.00 (-6.9%), Swedish (reuse)
  4.76 -> 4.51 (-5.4%), mixed (reuse) 4.03 -> 3.83 (-5.0%). The UTF-16
  rows are unchanged.

## Tenth pass: IDNA caller buffers and layout probes

### Kept

- **Caller-buffer IDNA entries.** `toAsciiInto` and `toUnicodeInto` append
  the result to the caller's buffer, matching ICU's
  `uidna_nameToASCII_UTF8`/`nameToUnicode_UTF8` contract. The fair IDNA
  rows now use them; full-suite minima: toUnicode 128.0 -> 124.6 ns/op
  and toASCII 208.9 -> 203.8 (-2.4 to -2.7%) by skipping the allocating
  wrapper's allocation and free. A test compares the appended results
  with the allocating entries across ASCII, A-label, and Unicode
  domains.

### Rejected

- **Comptime-strength dispatch for the tailored Latin sink.** Making the
  sink generic over strength folded its level checks but instantiated
  the scan five times; the focused Swedish row regressed 75% from code
  size.
- **Plain-OR room check in the tailored sink.** Dropping the
  per-level selects measured +2.6% on the full-suite Swedish rows.
- **Mask-plus-ctz run end in the UTF-16 normalizer.** Locating the run
  boundary with `@ctz` on the vector lane mask regressed NFC Hebrew and
  Arabic by 14-16% in the full suite.
- **Exact-width byte copy in the single-byte encoder.** Replacing the
  ASCII run memcpy with sized unaligned stores measured -10% on the
  focused accents row but left the full-suite accents row at -1% and
  regressed IBM866 by 17% through code placement.
- **Exact-width identity-run copy in UTF-16 case folding.** Sized stores
  for one- to four-unit runs measured 5-10% slower on both case rows.
- **Out-of-line lower-case body.** Moving only the simple lower
  instantiation out of line cost the lower row 5-15%.

## Eleventh pass: vectorized shaping encoder and A/B of the UTF-8 row

### Rejected

- **Sixteen-lane three-byte encoder in `encodeUtf8Append`.** The shaped
  output is words of five or six presentation forms separated by spaces,
  so a sixteen-scalar window almost never contains only three-byte
  scalars. Building the lane vector and failing the range check costs
  more than the scalar encode it replaces: paired full-suite rounds put
  Arabic shaping (into) at 7.46 -> 8.27 ns/B (+10.8%) and 7.47 -> 8.26
  (+10.5%), with the UTF-16 rows level (5.83 vs 5.82), so the regression
  is in the encoder, not the machine. The host was loaded during the
  run; the minima (4.08 base vs 8.26 variant) are not comparable across
  rounds, but the same-round pairs are.
  The probe also exposed a Zig 0.16 backend issue: the full bench
  compiles the same `storeThreeByteScalars` calls, but the focused
  `bench-shape-build` fails in ReleaseFast with "Assigned value does not
  match type of forward declaration", and a standalone reproduction
  fails the same way. A concrete wrapper, a `u16` lane build, and an
  exact copy of the charset loop did not change it, so the trigger
  depends on surrounding codegen context rather than the call shape.
  That is a second reason to keep the scalar loop.

## Twelfth pass: short ASCII runs in the single-byte encoder

### Rejected

- **Word-first ASCII run probe.** The UTF-8 to single-byte encoder tested
  a 32-byte vector window before the u64 scan, so every three- to
  six-byte run in accented prose paid a wide load and reduce that could
  never advance. Probing the first u64 before the vector skip moved the
  focused accents rows from 1.485 to 1.364 ns/B (allocating) and 1.398
  to 1.273 (into), a consistent 8-9% across four alternating rounds, and
  the full-suite fair row from 0.758 to 0.708 (-6.6%). The added bytes
  shifted the rest of the module, though: Arabic shaping regressed
  3.22-3.33 to 3.73-3.87 ns/B (utf16, +15%) and 3.09-3.96 to 3.77-4.36
  (utf16 into, +15-20%), UCA Swedish (reuse) 4.69-4.78 to 5.00-5.07
  (+7%), and windows-1252 to UTF-8 accents 0.661 to 0.706 (+7%), all
  consistent across the three alternating rounds. The trade is not
  worth a thin-row win.
- **Head-word copy for short ASCII runs.** `perf record` put 19% of the
  focused accents row in `memcpy` for three- to six-byte runs, and the
  run scan had already loaded the eight-byte word containing the run
  end. Writing that word into the reserved eight-byte slack removed the
  call: the focused into row went 0.795 to 0.718 ns/B (-9.7%, stable
  across four alternating rounds) and the allocating row 0.790 to 0.772
  (-2.3%). In the full binary the same row moved the other way, 0.802
  to 0.905 (+12.6%, variant stable at 0.903-0.914), while unrelated
  rows moved both directions (Arabic shaping utf16 into -12.2%, UCA
  Swedish reuse -5.9%, isNormalized ASCII +21.6%), so placement again
  decided the full-suite result. The eight-byte store is safe because
  `written` never exceeds the consumed input and the encoder reserves
  `input.len + 8`, but a focused-only win does not survive the suite.

## Thirteenth pass: widening the shaping UTF-16 decode

### Rejected

- **Vector UTF-16 decode in `decodeSource`.** The focused profile put
  23.6% of the utf16 shaping row in the scalar decode loop, so widening
  eight or sixteen units per store (with the surrogate test and a fused
  presentation-form range check) looked like a structural win. It was
  not: the focused row moved from 3.10-3.25 to 3.36-3.50 ns/B with
  sixteen lanes and to 3.36-3.44 with eight, against base minima of
  3.10-3.16 in the same rounds. The existing ASCII and U+0600..U+06FF
  scalar fast paths are already two branches plus a store, and the
  vector loop still leaves a scalar tail on these 24-40 unit texts, so
  the added test, widen, and range check outweigh the saved branches.

## Fourteenth pass: C3 lead reverse map

### Rejected

- **Direct C3 map for accented Latin.** Accented prose encodes as C3
  pairs, and the pair cache still paid a key load, a compare, and a
  binary search on each first occurrence. A comptime 64-entry map per
  single-byte table (U+00C0..U+00FF to the encoded byte, 0xFFFF for
  unmappable) answered the pair directly: the focused rows moved 0.842
  to 0.718 ns/B (allocating, -14.7%) and 0.803 to 0.668 (into, -16.8%),
  and the full-suite fair row 0.756 to 0.653 (-13.6%). The layout cost
  was too broad: 16 rows regressed by 5% or more, including Arabic
  shaping (utf16 into) 3.14 -> 3.38 (+7.5%), windows-1252 to UTF-8
  accents 0.660 -> 0.716 (+8.5%), title German 3.84 -> 4.28 (+11.4%),
  and UCA Chinese pinyin (cp) 0.955 -> 1.063 (+11.3%), against 12 rows
  improved by 5% or more. The thinnest same-contract margin would drop
  from 1.52x to 1.41x, so the map is not kept.
  A diagnostic build that emitted the 2.5 KB map without using it
  reproduced the sensitivity (Shift_JIS +11.5%, NFC Chinese +7.8%,
  isNormalized Chinese +8.0%), so the collateral is table placement
  rather than the encoder branch.

## Fifteenth pass: shaping without the widening round trip

Both attempts skipped the validating u16-to-u21 decode and the scalar
u21-to-u16 encode. A stubbed-engine build put the general pipeline at
1.07 ns/B of the 3.1 ns/B row, so the round trip looked like the last
large lever.

### Rejected

- **Generic in-place u16 engine.** `shapeUnicode`, the generated-space
  compaction, marker movers, edge-space scan, and buffer inversion were
  made generic over the unit type, and a BMP-only direct pipeline
  shaped in the caller's spare capacity. The conformance suite caught
  one bug immediately: the logical output must keep leading and
  trailing spaces in place and reverse only the middle, matching
  `encodeUtf16AppendReversed`. After fixing that, all 15 shaping tests
  passed, but the focused row moved only 3.10 to 3.03 ns/B: the direct
  pipeline saved 0.38 ns/B (stub 1.07 to 0.69), while the u16 engine
  ran about 0.36 ns/B slower than the u21 engine, cancelling it.
- **u21 widen/narrow hybrid.** Keeping the proven u21 engine and
  vectorizing only the widen and narrow passes (sixteen lanes, masking
  the u21 padding bits before narrowing, reversing the middle with a
  lane permute) saved 0.29 ns/B of pipeline (stub 1.07 to 0.78) and
  moved the focused row 3.10 to 3.03 (-2.3%). In the full suite the
  utf16 shaping rows improved 3.4-6.7% at the minima, but the layout
  shift cost UCA Swedish (reuse) 4.77-5.01 to 5.01-5.14 (+5%) and
  Arabic shaping (into) 3.94 to 4.29 (+8.7%), so the thinnest margin
  would drop from 1.52x to 1.45x; the aggregate was neutral (mean
  -0.07%, median 0.00%). The 191-line fast-path fork is not worth a
  noise-level gain.

## Sixteenth pass: C3 identity arithmetic in the single-byte encoder

### Kept

- **C3 identity encoding.** A comptime mask marks the single-byte tables
  whose U+00C0..U+00FF range maps to the identical byte. On those tables
  the C3 pair path forms the byte from the continuation bits
  (`(second & 0x3F) | 0xC0`) instead of probing the pair cache or the
  reverse table; windows-1252, the accents target, qualifies. Focused
  rows: 0.794 to 0.682 ns/B (allocating, -14.1%) and 0.818 to 0.631
  (into, -22.9%). The 5+3 fair re-profile puts the row at 0.753 to 0.628
  ns/B (-16.6%), ratio 1.52x to 1.81x, and it is no longer among the
  thinnest same-contract rows. The footprint is one comptime integer and
  a bool in the resolved view, so the placement cost stayed modest:
  UTF-8 to Shift_JIS moved 0.575 to 0.633, UCA compare mixed early
  (utf16) 2.763 to 3.007, and UTF-16LE to UTF-32LE Chinese 0.069 to
  0.074, while isNormalized mixed (utf16) improved 0.337 to 0.307 and
  UTF-32LE to UTF-16LE Chinese 0.093 to 0.088.

## Seventeenth pass: ASCII runs in the tailored Latin scan

### Rejected

- **Compact-table ASCII run in `scanTailoredLatinElements`.** When the
  tailoring starts no rule at ASCII, the scan can emit ASCII scalars from
  the compact root table instead of probing the page index and the
  pooled Latin table per scalar. The focused Swedish rows did not move:
  reuse 4.446-4.860 to 4.601-4.834 ns/B (minima +3.5%, medians level)
  and utf16 4.036-4.364 to 4.313-4.556 (minima +6.9%). The run loop
  still calls the fused sink per scalar, and the added untailored test
  on every non-ASCII scalar offsets the saved index probes, so the scan
  stays as it was.

## Eighteenth pass: identity pairs in the single-byte decoder

### Rejected

- **C3 identity decode shortcut and run interleave.** The windows-1252
  to UTF-8 row already writes a precomputed four-byte UTF-8 expansion per
  high byte, so the identity pair (0xC3, 0x80|(b&0x3F)) adds arithmetic
  instead of removing a table read. The sixteen-byte interleave only
  fires on consecutive high bytes, and accented prose has isolated ones.
  Focused probe: 0.823-0.892 to 1.112-1.148 ns/B (+30%); gating the
  wide block on a second high byte made it slightly worse. The expanded
  table stays.

## Nineteenth pass: bulk target reservation in transliteration passes

### Rejected

- **One reservation per matched target.** The streaming pass emitted each
  target scalar with a checked append, so the Katakana-Latin-BGN profile
  showed 21.7% in the capacity check. Reserving `target_len + repeat_len`
  once per match and using `appendAssumeCapacity` moved the focused row
  16.304 to 16.257 ns/B (-0.3%), which is noise. Most rules emit one or
  two scalars, so the per-match reservation costs what the appends saved;
  the row's time is in the rule matcher and the pre-normalization pass,
  not allocation.

## Twentieth pass: head-word copy in the single-byte decoder

### Rejected

- **Reusing the probed word for short ASCII runs.** The decoder's ASCII
  run scan already loads the eight-byte word containing the run end, and
  the reserved slack allows writing it whole. The focused probe moved
  0.827 to 0.751 ns/B (-9.2%), and the full-suite target row moved 0.683
  to 0.572 (-16.3%) with IBM866 also -7.5%. The layout shift cost too
  much elsewhere: Arabic shaping (utf16 into) 3.064 to 3.665 (+19.6%),
  Arabic shaping (utf16) +15.0%, UTF-16LE to UTF-32LE Chinese +13.4%,
  and UCA Chinese root +11.3%, against four rows improved by 5% or more
  and a mean of +0.85%. The thinnest same-contract margin would fall
  from 1.52x to 1.29x, so the copy stays as `@memcpy`.

## Twenty-first pass: size-compensated decode copy

### Rejected

- **Head-word decode copy plus pair-cache removal.** Removing the
  two-byte pair cache (the C3 identity path now covers the accented
  prose it served) offsets the decoder's code growth, so the combined
  change was expected to keep the shaping layout. It did not: the
  full-suite target rows improved again (windows-1252 to UTF-8 accents
  0.662 to 0.573, -13.4%; IBM866 0.531 to 0.477, -10.2%; title German
  -10.1%), and the encode row stayed level (0.626 to 0.638, +1.9%), but
  Arabic shaping (utf16 into) still moved 3.118 to 3.681 (+18.1%) and
  the Swedish rows 5-8% worse. The aggregate was neutral (mean -0.00%)
  while the thinnest margin would fall from 1.52x to 1.28x. The decoder
  shift follows the ASCII-run path itself, not the module's net size,
  so compensation does not help.
