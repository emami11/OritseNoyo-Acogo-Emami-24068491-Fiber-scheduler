//! Unit tests for the scheduler and yield, using std.testing.

const std = @import("std");
const testing = std.testing;
const sch = @import("scheduler.zig");

// Fibers are plain `fn () void`, so they report through a small global log.
var log: [1024]u8 = undefined;
var log_len: usize = 0;

fn reset() void {
    log_len = 0;
}
fn record(c: u8) void {
    log[log_len] = c;
    log_len += 1;
}
fn logged() []const u8 {
    return log[0..log_len];
}

fn fa() void {
    record('A');
    sch.yield();
    record('a');
    sch.fiber_exit();
}
fn fb() void {
    record('B');
    sch.fiber_exit();
}

test "yield: fiber resumes after the yield, once the others have run" {
    reset();
    sch.spawn(fa, null);
    sch.spawn(fb, null);
    sch.do_it();
    try testing.expectEqualStrings("ABa", logged());
}

fn multi(comptime tag: u8) fn () void {
    return struct {
        fn run() void {
            record(tag);
            sch.yield();
            record(tag);
            sch.yield();
            record(tag);
            sch.fiber_exit();
        }
    }.run;
}

test "yield: fibers are scheduled round-robin" {
    reset();
    sch.spawn(multi('x'), null);
    sch.spawn(multi('y'), null);
    sch.spawn(multi('z'), null);
    sch.do_it();
    try testing.expectEqualStrings("xyzxyzxyz", logged());
}

fn yield_outside() void {
    sch.yield(); // not in a fiber: must be a harmless no-op
    record('k');
    sch.fiber_exit();
}

test "yield outside a fiber does nothing" {
    reset();
    sch.yield();
    try testing.expectEqual(@as(usize, 0), log_len);
    sch.spawn(yield_outside, null);
    sch.do_it();
    try testing.expectEqualStrings("k", logged());
}

const Counter = struct { n: u32 = 0 };

fn counting() void {
    const c = sch.get_data_as(Counter).?;
    for (0..3) |_| {
        c.n += 1;
        sch.yield();
    }
    sch.fiber_exit();
}

test "yield + get_data: fibers share data and each keeps its own pointer" {
    reset();
    var c = Counter{};
    sch.spawn(counting, &c);
    sch.spawn(counting, &c);
    sch.do_it();
    try testing.expectEqual(@as(u32, 6), c.n);
}

fn data_after_yield() void {
    const p = sch.get_data_as(u8).?;
    const before = p.*;
    sch.yield(); // other fiber runs here and sees *its own* data
    record(if (sch.get_data_as(u8).? == p and p.* == before) 'T' else 'F');
    sch.fiber_exit();
}

test "get_data still returns the right pointer after a yield" {
    reset();
    var a: u8 = 1;
    var b: u8 = 2;
    sch.spawn(data_after_yield, &a);
    sch.spawn(data_after_yield, &b);
    sch.do_it();
    try testing.expectEqualStrings("TT", logged());
}

test "slots are reused after do_it, so spawn can be used many rounds" {
    reset();
    for (0..200) |_| {
        sch.spawn(fa, null);
        sch.spawn(fb, null);
        sch.do_it();
    }
    try testing.expectEqual(@as(usize, 600), log_len);
}

// ---- the brief's plain Task 2 example: spawn + do_it, no yield, no data ----
fn plain1() void {
    record('1');
    sch.fiber_exit();
}

fn plain2() void {
    record('2');
    sch.fiber_exit();
}

test "spawn + do_it: fibers run to completion in FIFO order" {
    reset();
    sch.spawn(plain1, null);
    sch.spawn(plain2, null);
    sch.do_it();
    try testing.expectEqualStrings("12", logged());
}

// ---- spawn called from inside a running fiber ----
fn child() void {
    record('c');
    sch.fiber_exit();
}

fn parent() void {
    record('p');
    sch.spawn(child, null);
    record('P');
    sch.fiber_exit();
}

test "spawn from inside a fiber queues the child" {
    reset();
    sch.spawn(parent, null);
    sch.do_it();
    try testing.expectEqualStrings("pPc", logged());
}

// ---- producer / consumer ----
const Chan = struct { value: u32 = 0, full: bool = false, done: bool = false, sum: u32 = 0 };

fn prod() void {
    const ch = sch.get_data_as(Chan).?;
    for (1..11) |i| {
        while (ch.full) sch.yield();
        ch.value = @intCast(i);
        ch.full = true;
    }
    ch.done = true;
    sch.fiber_exit();
}
fn cons() void {
    const ch = sch.get_data_as(Chan).?;
    while (true) {
        if (ch.full) {
            ch.sum += ch.value;
            ch.full = false;
        } else if (ch.done) break else sch.yield();
    }
    sch.fiber_exit();
}

test "producer/consumer delivers every value exactly once" {
    var ch = Chan{};
    sch.spawn(cons, &ch); // order must not matter
    sch.spawn(prod, &ch);
    sch.do_it();
    try testing.expectEqual(@as(u32, 55), ch.sum);
}