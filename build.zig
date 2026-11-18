const std = @import("std");

fn addContextAssembly(exe: *std.Build.Step.Compile, b: *std.Build) void {
    exe.root_module.addAssemblyFile(b.path("ct_lib/context.s"));
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const context_test = b.addExecutable(.{
        .name = "task1_context",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/task1_context.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    addContextAssembly(context_test, b);

    const context_run = b.addRunArtifact(context_test);

    const context_step = b.step(
        "context",
        "Run the Task 1 context-switching demonstration",
    );
    context_step.dependOn(&context_run.step);

    const fibers = b.addExecutable(.{
        .name = "task1_fibers",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/task1_fibers.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    addContextAssembly(fibers, b);

    const fibers_run = b.addRunArtifact(fibers);

    const fibers_step = b.step(
        "fibers",
        "Run the Task 1 fiber demonstration",
    );
    fibers_step.dependOn(&fibers_run.step);
}
