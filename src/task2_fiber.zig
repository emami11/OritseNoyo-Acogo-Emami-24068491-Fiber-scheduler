//! Task 2: runs foo through the Fiber type.

const std = @import("std");
const Fiber = @import("fiber.zig").Fiber;
const Context = @import("fiber.zig").Context;

extern fn get_context(context: *Context) callconv(.c) c_int;
extern fn set_context(context: *Context) callconv(.c) void;

var scheduler_context: Context = undefined;
var foo_fiber: Fiber = undefined;
var foo_finished = false;

fn fiber_exit() noreturn {
    set_context(&scheduler_context);
    unreachable;
}

fn foo() void {
    std.debug.print("you called foo\n", .{});

    foo_finished = true;
    fiber_exit();
}

pub fn main() void {
    // Save the scheduler context.
    _ = get_context(&scheduler_context);

    // If foo has already finished, execution has returned
    // here from fiber_exit(), so do not start it again.
    if (!foo_finished) {
        foo_fiber.init(foo, null);

        const foo_context = foo_fiber.get_context();

        set_context(foo_context);
    }

    std.debug.print("foo fiber has finished.\n", .{});
}
