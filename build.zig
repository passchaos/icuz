const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const regexz_dep = b.dependency("regexz", .{
        .target = target,
        .optimize = optimize,
    });

    const backend_options = b.addOptions();
    backend_options.addOption(
        bool,
        "regexz_backend",
        b.option(
            bool,
            "regexz-backend",
            "Run exactly lowering ICU patterns on the regexz engine",
        ) orelse true,
    );
    const backend_options_module = backend_options.createModule();

    const mod = b.addModule("icuz", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "regexz", .module = regexz_dep.module("regexz") },
            .{ .name = "build_options", .module = backend_options_module },
        },
    });

    const test_filters = b.option(
        [][]const u8,
        "filter",
        "Only run tests matching these filters (repeatable)",
    ) orelse &.{};
    const tests = b.addTest(.{
        .root_module = mod,
        .filters = test_filters,
    });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run icuz Unicode tests");
    test_step.dependOn(&run_tests.step);

    const python = b.option(
        []const u8,
        "python-exe",
        "Python 3 executable used by data verification",
    ) orelse "python3";
    const verify = b.addSystemCommand(&.{
        python,
        "tools/unicode/verify_committed.py",
    });
    const verify_step = b.step(
        "unicode-verify",
        "Verify committed Unicode blobs, generated sources, and generators",
    );
    verify_step.dependOn(&verify.step);

    // Small self-contained programs that demonstrate the public API. They
    // build with the default optimize mode so they stay debuggable.
    const example_names = [_][]const u8{
        "normalize",
        "case",
        "collation",
        "charset",
        "idna",
        "properties",
        "shape",
    };
    const examples_step = b.step("examples", "Build the example programs");
    const run_examples_step = b.step(
        "run-examples",
        "Build and run the example programs",
    );
    for (example_names) |name| {
        const example = b.addExecutable(.{
            .name = b.fmt("example-{s}", .{name}),
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("examples/{s}.zig", .{name})),
                .target = target,
                .optimize = optimize,
                .imports = &.{
                    .{ .name = "icuz", .module = mod },
                },
            }),
        });
        examples_step.dependOn(&b.addInstallArtifact(example, .{}).step);
        run_examples_step.dependOn(&b.addRunArtifact(example).step);
    }

    const bench_icuz = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = .ReleaseFast,
        .imports = &.{
            .{ .name = "regexz", .module = regexz_dep.module("regexz") },
            .{ .name = "build_options", .module = backend_options_module },
        },
    });
    const bench = b.addExecutable(.{
        .name = "icuz-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/bench.zig"),
            .target = target,
            .optimize = .ReleaseFast,
            // The harness times with clock_gettime through std.c.
            .link_libc = true,
            .imports = &.{
                .{ .name = "icuz", .module = bench_icuz },
            },
        }),
    });
    const run_bench = b.addRunArtifact(bench);
    const bench_step = b.step("bench", "Run icuz microbenchmarks");
    bench_step.dependOn(&run_bench.step);
    b.step("bench-build", "Build the icuz microbenchmark harness")
        .dependOn(&b.addInstallArtifact(bench, .{}).step);

    const collation_bench = b.addExecutable(.{
        .name = "icuz-collation-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/collation.zig"),
            .target = target,
            .optimize = .ReleaseFast,
            .link_libc = true,
            .imports = &.{
                .{ .name = "icuz", .module = bench_icuz },
            },
        }),
    });
    const run_collation_bench = b.addRunArtifact(collation_bench);
    if (b.args) |args| run_collation_bench.addArgs(args);
    const collation_bench_step = b.step(
        "bench-collation",
        "Run focused collation microbenchmarks",
    );
    collation_bench_step.dependOn(&run_collation_bench.step);
    b.step("bench-collation-build", "Build the focused collation benchmark")
        .dependOn(&b.addInstallArtifact(collation_bench, .{}).step);

    const shape_bench = b.addExecutable(.{
        .name = "icuz-shape-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/shape.zig"),
            .target = target,
            .optimize = .ReleaseFast,
            .link_libc = true,
            .imports = &.{
                .{ .name = "icuz", .module = bench_icuz },
            },
        }),
    });
    const run_shape_bench = b.addRunArtifact(shape_bench);
    if (b.args) |args| run_shape_bench.addArgs(args);
    const shape_bench_step = b.step(
        "bench-shape",
        "Run focused Arabic shaping microbenchmarks",
    );
    shape_bench_step.dependOn(&run_shape_bench.step);
    b.step("bench-shape-build", "Build the focused Arabic shaping benchmark")
        .dependOn(&b.addInstallArtifact(shape_bench, .{}).step);

    const charset_bench = b.addExecutable(.{
        .name = "icuz-charset-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/charset.zig"),
            .target = target,
            .optimize = .ReleaseFast,
            .link_libc = true,
            .imports = &.{
                .{ .name = "icuz", .module = bench_icuz },
            },
        }),
    });
    const run_charset_bench = b.addRunArtifact(charset_bench);
    if (b.args) |args| run_charset_bench.addArgs(args);
    const charset_bench_step = b.step(
        "bench-charset",
        "Run focused charset conversion microbenchmarks",
    );
    charset_bench_step.dependOn(&run_charset_bench.step);
    b.step("bench-charset-build", "Build the focused charset benchmark")
        .dependOn(&b.addInstallArtifact(charset_bench, .{}).step);

    const case_bench = b.addExecutable(.{
        .name = "icuz-case-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/case.zig"),
            .target = target,
            .optimize = .ReleaseFast,
            .link_libc = true,
            .imports = &.{
                .{ .name = "icuz", .module = bench_icuz },
            },
        }),
    });
    const run_case_bench = b.addRunArtifact(case_bench);
    if (b.args) |args| run_case_bench.addArgs(args);
    const case_bench_step = b.step(
        "bench-case",
        "Run focused UTF-16 case mapping microbenchmarks",
    );
    case_bench_step.dependOn(&run_case_bench.step);
    b.step("bench-case-build", "Build the focused case benchmark")
        .dependOn(&b.addInstallArtifact(case_bench, .{}).step);

    const idna_bench = b.addExecutable(.{
        .name = "icuz-idna-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/idna.zig"),
            .target = target,
            .optimize = .ReleaseFast,
            .link_libc = true,
            .imports = &.{
                .{ .name = "icuz", .module = bench_icuz },
            },
        }),
    });
    const run_idna_bench = b.addRunArtifact(idna_bench);
    if (b.args) |args| run_idna_bench.addArgs(args);
    const idna_bench_step = b.step(
        "bench-idna",
        "Run focused IDNA microbenchmarks",
    );
    idna_bench_step.dependOn(&run_idna_bench.step);
    b.step("bench-idna-build", "Build the focused IDNA benchmark")
        .dependOn(&b.addInstallArtifact(idna_bench, .{}).step);

    const utf8_bench = b.addExecutable(.{
        .name = "icuz-utf8-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/utf8/bench.zig"),
            .target = target,
            .optimize = .ReleaseFast,
            .link_libc = true,
            .imports = &.{.{
                .name = "validate",
                .module = b.createModule(.{
                    .root_source_file = b.path("src/unicode/scalar/validate.zig"),
                    .target = target,
                    .optimize = .ReleaseFast,
                }),
            }},
        }),
    });
    const install_utf8_bench = b.addInstallArtifact(utf8_bench, .{});
    b.step("bench-utf8-build", "Build the file-driven UTF-8 validation benchmark")
        .dependOn(&install_utf8_bench.step);

    const utf16_bench = b.addExecutable(.{
        .name = "icuz-utf16-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/utf16/bench.zig"),
            .target = target,
            .optimize = .ReleaseFast,
            // Match the external release controls and keep hot-loop layout
            // independent of debug-info codegen.
            .strip = true,
            .link_libc = true,
            .imports = &.{.{
                .name = "utf16",
                .module = b.createModule(.{
                    .root_source_file = b.path("src/unicode/utf16.zig"),
                    .target = target,
                    .optimize = .ReleaseFast,
                    .strip = true,
                }),
            }},
        }),
    });
    b.step("bench-utf16-build", "Build the Unicode conversion benchmark")
        .dependOn(&b.addInstallArtifact(utf16_bench, .{}).step);
}
