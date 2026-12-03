//! Task 1b: runs foo and goo as fibers, each on its own 4096-byte stack, returning to main via fiber_exit.

const std = @import("std");

const Context = extern struct {
    rip: ?*anyopaque,
    rsp: ?*anyopaque,
    rbx: ?*anyopaque,
    rbp: ?*anyopaque,
    r12: ?*anyopaque,
    r13: ?*anyopaque,
    r14: ?*anyopaque,
    r15: ?*anyopaque,
};

extern fn get_context(context: *Context) callconv(.c) c_int;
extern fn set_context(context: *Context) callconv(.c) void;

var scheduler_context: Context = undefined;

var foo_stack: [4096]u8 = undefined;
var goo_stack: [4096]u8 = undefined;

var foo_context: Context = undefined;
var goo_context: Context = undefined;

var foo_finished = false;
var goo_finished = false;

/// Prepare the initial stack pointer for a fiber.
///
/// The System V AMD64 ABI requires a 16-byte aligned stack.
/// The 128-byte red zone below the stack pointer must also be
/// left available to the fiber.
fn prepare_stack(stack: *[4096]u8) ?*anyopaque {
    var stack_pointer: usize =
        @intFromPtr(stack) + stack.len;

    // Align the stack pointer to 16 bytes.
    stack_pointer &= ~@as(usize, 15);

    // Reserve the 128-byte System V red zone.
    stack_pointer -= 128;

    return @ptrFromInt(stack_pointer);
}

/// Return control from a fiber to the scheduler.
fn fiber_exit() noreturn {
    set_context(&scheduler_context);
    unreachable;
}

fn foo() void {
    std.debug.print("you called foo\n", .{});

    foo_finished = true;
    fiber_exit();
}

fn goo() void {
    std.debug.print("you called goo\n", .{});

    goo_finished = true;
    fiber_exit();
}

pub fn main() void {
    // Save the scheduler's current execution context.
    _ = get_context(&scheduler_context);

    // Prepare foo's context and its independent stack.
    foo_context = .{
        .rip = @constCast(@ptrCast(&foo)),
        .rsp = prepare_stack(&foo_stack),
        .rbx = null,
        .rbp = null,
        .r12 = null,
        .r13 = null,
        .r14 = null,
        .r15 = null,
    };

    // Prepare goo's context and its independent stack.
    goo_context = .{
        .rip = @constCast(@ptrCast(&goo)),
        .rsp = prepare_stack(&goo_stack),
        .rbx = null,
        .rbp = null,
        .r12 = null,
        .r13 = null,
        .r14 = null,
        .r15 = null,
    };

    // Start foo.
    if (!foo_finished) {
        set_context(&foo_context);
    }

    // foo has returned to the scheduler.
    // Now start goo.
    if (!goo_finished) {
        set_context(&goo_context);
    }

    std.debug.print("Both fibers have finished.\n", .{});
}
