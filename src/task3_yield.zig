//! Task 3: basic yield example and a producer/consumer sharing a Channel.

const std = @import("std");
const sch = @import("scheduler.zig");

// ---- Example 1: the assignment's basic yield example ----------------------
// Expected: fiber 1 before / fiber 2 / fiber 1 after

fn f1() void {
    std.debug.print("fiber 1 before\n", .{});
    sch.yield();
    std.debug.print("fiber 1 after\n", .{});
    sch.fiber_exit();
}

fn f2() void {
    std.debug.print("fiber 2\n", .{});
    sch.fiber_exit();
}

// ---- Example 2: producer / consumer sharing data via get_data -------------

const Channel = struct {
    value: i32 = 0,
    full: bool = false, // a value is waiting to be consumed
    done: bool = false, // the producer has finished
};

fn producer() void {
    const ch = sch.get_data_as(Channel).?;

    var i: i32 = 1;
    while (i <= 5) : (i += 1) {
        // Wait (politely) until the consumer has taken the previous value.
        while (ch.full) sch.yield();

        ch.value = i * i;
        ch.full = true;
        std.debug.print("produced {d}\n", .{ch.value});
    }

    ch.done = true;
    sch.fiber_exit();
}

fn consumer() void {
    const ch = sch.get_data_as(Channel).?;

    while (true) {
        if (ch.full) {
            std.debug.print("  consumed {d}\n", .{ch.value});
            ch.full = false;
        } else if (ch.done) {
            break;
        } else {
            sch.yield(); // nothing to consume yet
        }
    }

    sch.fiber_exit();
}

pub fn main() void {
    std.debug.print("--- basic yield ---\n", .{});
    sch.spawn(f1, null);
    sch.spawn(f2, null);
    sch.do_it();

    std.debug.print("--- producer / consumer ---\n", .{});
    var ch = Channel{};
    sch.spawn(producer, &ch);
    sch.spawn(consumer, &ch);
    sch.do_it();

    std.debug.print("Scheduler finished.\n", .{});
}