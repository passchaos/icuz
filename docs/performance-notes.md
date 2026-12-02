# Performance notes

Implementation notes behind the fast paths. The measured profiles live
under [performance/](performance/).

Scalar properties use deduplicated two-stage page tables: a `u16` page index
plus one packed payload word per scalar. `General_Category` and the binary
properties share one `u16` word, while `Canonical_Combining_Class` and the four
normalization quick-check forms use compact byte tables. ASCII is materialized
at compile time, so prose lookups avoid both the page indirection and the
generated-data cache footprint. Public UTF-8 entry points validate with a
vectorized checker: the portable path carries continuation masks between
32-byte windows and rejects overlongs, surrogates, and out-of-range scalars in
the same pass. LLVM builds targeting AVX2 use lookup4 nibble classification
from 35 bytes onward, with overlapping vector loads and two windows per error
check. Dense short inputs use one padded lookup window; complete 32-byte
inputs construct their lookbehind in registers. A shared ASCII span scan
consumes the prefix once and batches up to 128 bytes per high-bit check;
short ASCII tails use an overlapping word load. All paths stay within the
input slice, so validating `compare` and iterator entry points avoid a scalar-by-scalar pass.

Normalization and case mapping also have direct ASCII paths. Pure-ASCII text is
already normalized in every form and can be checked with a word-at-a-time scan;
ASCII case conversion is a single byte loop instead of a generated record
search, while non-ASCII case mapping decodes with the packed scalar decoder,
maps ASCII runs in place, resolves each scalar through a per-page index and
mapped-codepoint mask before a short in-page search, and serves Latin-1
mappings from compile-time tables; two-byte sequences whose mapping stays
inside U+0080..U+07FF resolve through a lazily built pair table so the common
non-ASCII mappings skip the decoder, record search, and re-encode, with final
sigma as the only context check; the full mappings share the Latin-1
byte-offset path because their result equals the simple mapping there, short
ASCII runs between non-ASCII scalars map the leading bytes of a failed vector
chunk in one store, and UTF-16 entry points (`lowerInto`, `upperInto`,
`foldInto`) map units directly with the same tables. Normalization runs per
starter segment: one-code-point segments skip
canonical ordering and composition entirely, a composition-second page table
keeps ordinary starters out of the composition binary search, and simple-page
bitmaps let CJK and other non-decomposing scripts skip all three per-scalar
lookups. UTF-8 validation is fused into the quick check through an inlined
scalar decoder that rejects truncation, overlongs, and surrogates without the
generic `std.unicode` helpers, the fused scan jumps to the first high-bit byte
eight bytes at a time while keeping single-byte runs on the scalar loop, CJK
scalars whose whole 3-byte lead range is simple are validated and
skipped in runs without decoding, inert CJK punctuation and fullwidth forms
skip both the decoder and the table probes and join the surrounding
ideograph run in the fused scan and in the UTF-8/UTF-16 quick checks, stable
spans before and between changes are
copied verbatim, and the segment engine streams UTF-8 straight to the output
sink with ASCII runs bulk-copied. Decoded scalars and their byte lengths travel
as one packed `u32`, avoiding the stack temporaries an optional struct return
would create, and combining marks that are their own decomposition are copied
straight into the segment. The quick-check scan doubles as UTF-8 validation, so
a text that is already normalized never pays a second validation pass; when the
scan stops early, only the unscanned suffix is validated. UTF-16 input runs the
same segment scan directly: surrogate pairs decode into a packed register,
canonical segments are built on the stack, and the result is emitted as UTF-16
units, so no codepoint intermediate is allocated. `*AssumeValid` entry
points run their UTF-8 assertion only in safe builds, so release callers do not
pay for a second validation pass.

Collation keeps five fast paths: a flat 128-entry ASCII table, a compile-time table
for Latin-1 and Latin Extended-A/B (decomposed on the stack) that bypasses the
page tables for un-tailored Latin text, a tailored Latin path that matches the
locale's rules through the page index and fills the rest from the root table,
a direct emitter for text whose code points all take implicit weights (Han,
unassigned), and per-tailoring first-code-point page indexes built on first
use and published lock-free. Each page index also carries a direct table for
code points below U+1000, so Latin and other early-script rules resolve
without a search, a 256-entry atomic cache of the first rule for recently
matched code points, and a small open-addressed table of two-scalar rules so
the common tailored contraction skips the ordered matcher; above U+1000, rule
records carry their first code point inline so binary-search probes are a
single load. Collation elements start in
a stack buffer, so typical sort keys allocate only the returned key, and the
NFD pass over Latin text handles ASCII without a decomposition lookup. Element
appends inline into the stack buffer, implicit weights are computed inline,
and ASCII runs widen eight scalars per step while UTF-8 input is decoded.
Three-byte sequences, which dominate CJK keys, decode in a run without the
general decoder for both short and long inputs, the NFD quick check is fused
into that decode so normalized CJK text skips a second scan, and tailored keys
emit their levels while the elements are produced instead of rescanning an
element buffer once per level; long keys collect each level in a growable
buffer and root keys reserve their level buffers up front. Comparisons skip a
validated common prefix whose last eight scalars are inert and start no
contraction, compare a bounded region when the strings differ early, and use a
first-primary check that decides ASCII and sparse-script differences without
building a key. `compareAssumeValid` and `sortKeyIntoAssumeValid` drop the
UTF-8 validation pass for callers that already proved their input valid.
UAX #29 word, sentence, and grapheme segmentation classify ASCII bytes through
compile-time tables, and ASCII grapheme clusters are returned without decoding;
the word, sentence, and line-break iterators carry scalars and offsets as
separate registers instead of decoded-struct temporaries, and line-break
decisions take the boundary offsets directly; CJK runs replay interior
boundaries without property lookups, a space run followed by an L jamo
resolves its LB31 boundary without the rule engine, and the Hangul and
Unicode word-run scanners are gated on the lead byte so other scripts skip
the call. Bidi resolution reserves
the run and per-sequence scratch arrays once per paragraph, links isolating
runs through a presence bitmap instead of clearing a 126-entry table, fuses
UTF-8 validation into the scalar scan, and skips the European-separator and
number follow-up passes when the sequence contains none.
Charset
reverse indexes carry compile-time page indexes and a split layout (sorted
`u32` code points, then parallel `u16` pointers), so DBCS encoders
binary-search only one 256-code-point page; hot stateless conversion pairs
run comptime-specialized loops that append into reserved capacity with no
per-character dispatch or capacity checks, each DBCS encoder keeps a small
atomic cache of recent reverse lookups, UTF-8 to DBCS pairs use a fused
decode/encode loop, and DBCS to UTF-8 pairs write UTF-8 bytes directly; GBK
decoding is fused into the UTF-8 converter so two-byte prose pays no decoder
call or result-union dispatch. Both paths fall back to the generic converter
on any error.

Transliteration passes precompute their literal-entry bounds and store a
parallel `u32` first-code-point array, so per-character rule lookup
binary-searches a compact array instead of decoding 34-byte entry records.
Passes without insertion, cursor-repositioning, or captured-context rules
stream into a fresh output buffer instead of shifting the remaining input,
keeping expanding mappings linear. Filtered transforms resolve each pass's
range and streamability once and reuse it for every input run, and run the
whole text in one compound when the unfiltered characters are ASCII
boundaries and every rule source and context stays inside the filter set
(the cached safety decision avoids rescanning the rule table per word).
Latin-ASCII skips rule matching entirely when accent stripping leaves pure
ASCII text, and root collation emits its three levels directly while
scanning, with a precomputed ASCII element table for mixed-script keys.
