const std = @import("std");

fn addContextAssembly(exe: *std.Build.Step.Compile, b: *std.Build) void {
    exe.root_module.addAssemblyFile(b.path("ct_lib/context.s"));
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // -------------------------
    // Task 1: Context switching
    // -------------------------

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

    // -------------------------
    // Task 1: Fibers
    // -------------------------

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

    // -------------------------
    // Task 2: Fiber type demo
    // -------------------------

    const task2_fiber = b.addExecutable(.{
        .name = "task2_fiber",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/task2_fiber.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    addContextAssembly(task2_fiber, b);

    const task2_fiber_run = b.addRunArtifact(task2_fiber);

    const task2_fiber_step = b.step(
        "task2_fiber",
        "Run the Task 2 Fiber type demonstration",
    );

    task2_fiber_step.dependOn(&task2_fiber_run.step);

    // -------------------------
    // Task 2: Scheduler
    // -------------------------

    const task2_scheduler = b.addExecutable(.{
        .name = "task2_scheduler",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/task2_scheduler.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    addContextAssembly(task2_scheduler, b);

    const task2_run = b.addRunArtifact(task2_scheduler);

    const task2_step = b.step(
        "task2",
        "Run the Task 2 scheduler and shared-data demonstration",
    );

    task2_step.dependOn(&task2_run.step);

    // -------------------------
    // Task 3: yield
    // -------------------------

    const task3_yield = b.addExecutable(.{
        .name = "task3_yield",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/task3_yield.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    addContextAssembly(task3_yield, b);

    const task3_run = b.addRunArtifact(task3_yield);

    const task3_step = b.step(
        "task3",
        "Run the Task 3 yield and producer/consumer demonstration",
    );

    task3_step.dependOn(&task3_run.step);

    // -------------------------
    // Task 3: unit tests
    // -------------------------

    const yield_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/yield_test.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    addContextAssembly(yield_tests, b);

    const yield_tests_run = b.addRunArtifact(yield_tests);

    const test_step = b.step(
        "test",
        "Run the unit tests",
    );

    test_step.dependOn(&yield_tests_run.step);
}