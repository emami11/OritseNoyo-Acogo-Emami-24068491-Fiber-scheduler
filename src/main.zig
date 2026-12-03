//! Early single-fiber experiment, not part of any build step.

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

var stack: [4096]u8 = undefined;

fn fiber_exit() noreturn {
    set_context(&scheduler_context);
    unreachable;
}

fn foo() void {
    std.debug.print("Hello from foo!\n", .{});
    fiber_exit();
}

pub fn main() void {
    var context: Context = undefined;
    var entered_fiber = false;

    var stack_top = @intFromPtr(&stack) + stack.len;

    // Align the stack to a 16-byte boundary.
    stack_top &= ~@as(usize, 15);

    // Reserve the 128-byte System V red zone.
    stack_top -= 128;

    context.rsp = @ptrFromInt(stack_top);
    context.rip = @ptrCast(@constCast(&foo));

    _ = get_context(&scheduler_context);

    if (!entered_fiber) {
        entered_fiber = true;
        set_context(&context);
    }

    std.debug.print("Back in scheduler!\n", .{});
}