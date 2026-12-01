# ICU 78.3 thin-margin pass, 2026-12-02

> The final campaign numbers are in the
> [2026-12-02 fair-contract profile](icu78-suite-fair-contract-2026-12-02.md):
> all 83 rows lead ICU, mixed (utf16) is 1.77x, Shift_JIS 1.87x, GBK
> 2.29x, and the thinnest same-contract rows are Swedish (reuse) 1.38x
> and Arabic shaping (utf16 into) 1.54x.

The [fair-contract re-profile](icu78-suite-fair-contract-2026-12-01.md)
left UCA sort key mixed (utf16) at 1.40x and Arabic shaping (utf16
into) at 1.44x as the thinnest same-contract rows. This pass reworked
the UTF-16 sort-key decode, the root-collation dispatch, the tailored Latin
NFD copy, and the shaping UTF-16 decode. The
[variant log](thin-margin-variants-2026-12-01.md) records what was
kept and rejected.

## Method

- Intel Core i9-13900K, logical CPU 4, Linux x86-64. icuz built with
  `zig build bench-build` (ReleaseFast); ICU 78.3 is the same
  conda-forge package and unchanged harness (`bench/icu_bench.cpp`
  `6baac05f...`) as the fair profile.
- Base is `228d086`; the final tree adds the bulk UTF-16 decode, the
  complex-entry fast path, the combined sink capacity check, the
  out-of-line root fused emitter, and the two-store NFD copy.
- Three alternating full-suite rounds per binary, minimum per row. The
  ICU rows were re-run in the same session and match the fair-profile
  values (mixed 6.586 vs 6.521, Swedish 7.231 vs 7.213, shaping 4.758
  vs 4.734 ns/B), so the ratios use the same-session ICU minima. Host
  load averaged four to seven during the pass.
- The shaping row only gains an ASCII fast path in the UTF-16 decode
  (3-5% on the focused rows) and remains the noisiest; its focused
  harness spread 3.0-3.9 ns/B while the ICU row stayed near 4.8, so the
  fair-profile 1.44x range still applies.

## Results

Same-contract rows, ns/B, minimum of three rounds.

| Benchmark | Base icuz | Final icuz | ICU 78.3 | Final ratio |
|---|---:|---:|---:|---:|
| UCA sort key ASCII (reuse) | 2.133 | 2.072 | 8.090 | 3.90x |
| UCA sort key mixed (reuse) | 4.467 | 4.305 | 6.586 | 1.53x |
| UCA sort key Swedish (reuse) | 5.431 | 4.978 | 7.231 | 1.45x |
| UCA sort key Swedish | 5.522 | 5.104 | 7.231 | 1.42x |
| UCA sort key German phonebook | 5.609 | 5.455 | 9.874 | 1.81x |
| UCA sort key mixed (utf16) | 4.272 | 3.824 | 6.586 | 1.72x |
| UCA sort key Swedish (utf16) | 5.061 | 4.348 | 7.231 | 1.66x |
| UCA sort key Chinese pinyin | 1.305 | 1.322 | 3.458 | 2.62x |
| Arabic shaping (utf16 into) | 3.638 | 3.503 | 4.758 | 1.36-1.44x |
| UTF-8 -> Shift_JIS Japanese | 0.816 | 0.639 | 1.099 | 1.72x |
| UTF-8 -> GBK Chinese | 0.798 | 0.534 | 1.230 | 2.30x |
| UTF-8 -> EUC-KR Korean | 0.752 | 0.756 | 1.248 | 1.65x |

The mixed UTF-16 row moved from 1.40x to 1.73x, the mixed reuse row
from 1.33x to 1.55x, and the Swedish UTF-16 row from 1.40x to 1.64x.
Swedish reuse improved from 1.30x to 1.45x, so the thinnest
same-contract collation row is now Swedish reuse at 1.45x; the shaping
row is unchanged at 1.36-1.44x. The charset rows gained a leading
three-byte run kernel: Shift_JIS moved from 1.33x to 1.72x and GBK from
1.54x to 2.30x, with Korean unchanged. The Chinese pinyin row gave back about
3% in the full-suite binary while its reuse, code-point, and UTF-16
variants stayed level; its margin remains above 2.5x.

## What changed

- `utf16.decodeInto` widens eight non-surrogate units per iteration;
  the sort-key stack path consumes the whole remainder with it.
- Root complex scalars cache their single-scalar collation elements in
  a compact side table and emit them directly when the next scalar
  cannot extend a contraction. Supplementary unique single entries get
  the same check inline.
- Both fused level sinks use one combined capacity check per element
  instead of three.
- `appendRootLevelsFusedStrength` is out of line so its body no longer
  shifts the tailored Latin and Chinese cached-run loops inside
  `sortKeyCodepointsResolved`.
- `normalizeNfdLatinInto` writes one- and two-scalar decompositions
  with stores instead of a memcpy call.
- The tailored Latin fast path emits the three levels while it matches
  rules, instead of building an element buffer and rescanning it; the
  buffered scan stays as the overflow fallback.
- The shaping UTF-16 decode appends ASCII units (word spaces) directly
  instead of routing them through the general decoder.
- The UTF-8 to DBCS fast path converts a leading dense run of three-byte
  sequences sixteen scalars per validated vector block, with the pair and
  single-scalar paths handling the remainder.

Conformance: Debug 545/547 (2 environment skips) and ReleaseSafe
546/546.
