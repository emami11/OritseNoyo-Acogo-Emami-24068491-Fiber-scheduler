//! Task 2: two fibers share an integer through the data pointer given to spawn and read with get_data.

const std = @import("std");
const scheduler = @import("scheduler.zig");

fn fiber_exit() noreturn {
    scheduler.fiber_exit();
}

fn fiber1() void {
    const data = scheduler.get_data() orelse {
        std.debug.print("fiber 1: no data\n", .{});
        fiber_exit();
    };

    const value: *i32 = @ptrCast(@alignCast(data));

    std.debug.print("fiber 1: {d}\n", .{value.*});

    value.* += 1;

    fiber_exit();
}

fn fiber2() void {
    const data = scheduler.get_data() orelse {
        std.debug.print("fiber 2: no data\n", .{});
        fiber_exit();
    };

    const value: *i32 = @ptrCast(@alignCast(data));

    std.debug.print("fiber 2: {d}\n", .{value.*});

    fiber_exit();
}

pub fn main() void {
    var shared_value: i32 = 10;

    scheduler.spawn(fiber1, &shared_value);
    scheduler.spawn(fiber2, &shared_value);

    std.debug.print(
        "Before scheduler: shared_value address={x}\n",
        .{@intFromPtr(&shared_value)},
    );

    scheduler.do_it();

    std.debug.print("Scheduler finished.\n", .{});
}