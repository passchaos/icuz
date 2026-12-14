//! UAX #14 line breaking over borrowed source atoms, without UTF-8 expansion.

const scalar_value = @import("../scalar/root.zig");
const property_data = @import("properties.zig");
const rules = @import("rules.zig");

pub const Scalar = scalar_value.SourceScalar;
pub const Error = Scalar.Error;

pub const ScalarBreak = struct {
    byte_offset: usize,
    /// Index between atoms (0..scalars.len), independent of source bytes.
    /// Separate zero-length objects can produce breaks at the same byte.
    scalar_boundary: usize,
    kind: rules.BreakKind,
};

/// Borrows the scalar slice and retains only bounded UAX #14 rule history.
/// Source spans must be validated and remain alive for the iterator lifetime.
pub const ScalarIterator = struct {
    scalars: []const Scalar,
    cursor: usize = 0,
    state: rules.StreamState = .{},
    emitted_end: bool = false,

    /// Construct in constant time from a view whose source metadata and
    /// Unicode scalar values have already been validated at its owner.
    pub fn init(scalars: []const Scalar) ScalarIterator {
        return .{ .scalars = scalars };
    }

    /// Validate source coordinates once, then borrow the original slice.
    pub fn initValidated(scalars: []const Scalar) Error!ScalarIterator {
        try Scalar.validateView(scalars);
        return init(scalars);
    }

    pub fn next(self: *ScalarIterator) ?ScalarBreak {
        while (!self.emitted_end) {
            if (self.cursor == self.scalars.len) {
                self.emitted_end = true;
                if (self.scalars.len == 0) return null;
                return .{
                    .byte_offset = self.scalars[self.scalars.len - 1].byteEnd(),
                    .scalar_boundary = self.scalars.len,
                    .kind = .hard, // LB3, including object-only input.
                };
            }

            const boundary = self.cursor;
            const entry = self.scalars[boundary];
            const raw = property_data.lookup(entry.codepoint);
            const effective = rules.effectiveSignificant(
                entry.codepoint,
                boundary,
                boundary + 1,
                raw,
                self.state.lb9_base,
            );
            const kind = rules.decideWithLookahead(
                ScalarLookahead{ .scalars = self.scalars },
                &self.state,
                boundary == 0,
                boundary + 1,
                raw,
                if (effective) |*significant| significant else null,
            );
            self.state.consume(raw.class, effective);
            self.cursor += 1;
            if (kind) |value| {
                return .{
                    .byte_offset = entry.byte_start,
                    .scalar_boundary = boundary,
                    .kind = value,
                };
            }
        }
        return null;
    }
};

const ScalarLookahead = struct {
    scalars: []const Scalar,

    pub fn lookahead(
        self: ScalarLookahead,
        offset: usize,
        initial_lb9_base: rules.BreakClass,
    ) rules.Lookahead {
        var result = rules.Lookahead{};
        var cursor = offset;
        var lb9_base: ?rules.BreakClass = initial_lb9_base;
        while (cursor < self.scalars.len and result.second == null) : (cursor += 1) {
            const entry = self.scalars[cursor];
            const raw = property_data.lookup(entry.codepoint);
            if (rules.effectiveSignificant(
                entry.codepoint,
                cursor,
                cursor + 1,
                raw,
                lb9_base,
            )) |significant| {
                lb9_base = significant.class;
                if (result.first == null) {
                    result.first = significant;
                } else {
                    result.second = significant;
                }
            }
        }
        return result;
    }
};

test {
    _ = @import("scalar_iterator_test.zig");
}
