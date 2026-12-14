//! Borrowed Unicode atoms carrying original source coordinates.

const std = @import("std");
const scalar_value = @import("root.zig");

/// A Unicode scalar and its span in the caller's original UTF-8 source.
/// Native inline objects use U+FFFC with `byte_len == 0`; repeated anchors
/// remain separate atoms. Algorithms must traverse atom indexes rather than
/// infer progress from source byte coordinates.
pub const SourceScalar = struct {
    codepoint: u21,
    byte_start: usize,
    byte_len: u3,

    pub const Error = error{ InvalidScalar, InvalidSourceMapping };

    /// The view must have been validated before calculating its source end.
    pub fn byteEnd(self: SourceScalar) usize {
        return self.byte_start + @as(usize, self.byte_len);
    }

    /// Validate scalar values and ordered, nonoverlapping source spans.
    /// Gaps and a nonzero initial source coordinate are permitted so a view
    /// may describe a source subrange. Zero-length spans belong exclusively
    /// to U+FFFC native objects, including multiple objects at one anchor.
    /// This validates coordinates without requiring or allocating UTF-8.
    pub fn validateView(scalars: []const SourceScalar) Error!void {
        var previous_end: usize = 0;
        for (scalars) |entry| {
            if (!scalar_value.isValid(entry.codepoint)) return error.InvalidScalar;
            if ((entry.byte_len == 0 and entry.codepoint != 0xfffc) or
                entry.byte_start < previous_end or
                entry.byte_start > std.math.maxInt(usize) - @as(usize, entry.byte_len))
            {
                return error.InvalidSourceMapping;
            }
            previous_end = entry.byteEnd();
        }
    }
};
