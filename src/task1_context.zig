//! Task 1a: saves a context with get_context and restores it with set_context, so the message prints twice.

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

pub fn main() void {
    var context: Context = undefined;

    var x: i32 = 0;
    const volatile_x: *volatile i32 = &x;

    _ = get_context(&context);

    std.debug.print("a message\n", .{});

    if (volatile_x.* == 0) {
        volatile_x.* += 1;
        set_context(&context);
    }
}