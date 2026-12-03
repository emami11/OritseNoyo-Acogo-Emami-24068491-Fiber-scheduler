//! FIFO round-robin scheduler and the public API: spawn, do_it, yield, fiber_exit, get_data.

const FiberModule = @import("fiber.zig");

pub const Fiber = FiberModule.Fiber;
pub const Context = FiberModule.Context;

extern fn swap_context(
    out: *Context,
    in: *Context,
) callconv(.c) void;

extern fn set_context(
    context: *Context,
) callconv(.c) void;

const MAX_FIBERS = 64;

pub const Scheduler = struct {
    scheduler_context: Context = undefined,

    fibers: [MAX_FIBERS]Fiber = undefined,
    queue: [MAX_FIBERS]*Fiber = undefined,

    fiber_count: usize = 0,
    queue_head: usize = 0,
    queue_tail: usize = 0,
    queue_count: usize = 0,

    current_fiber: ?*Fiber = null,

    pub fn spawn(
        self: *Scheduler,
        function: *const fn () void,
        data: ?*anyopaque,
    ) void {
        if (self.fiber_count >= MAX_FIBERS) {
            @panic("maximum number of fibers reached");
        }

        const fiber = &self.fibers[self.fiber_count];
        self.fiber_count += 1;

        fiber.init(function, data);

        self.enqueue(fiber);
    }

    /// Put a fiber at the back of the run queue.
    fn enqueue(self: *Scheduler, fiber: *Fiber) void {
        if (self.queue_count >= MAX_FIBERS) {
            @panic("fiber run queue is full");
        }

        self.queue[self.queue_tail] = fiber;
        self.queue_tail = (self.queue_tail + 1) % MAX_FIBERS;
        self.queue_count += 1;
    }

    fn dequeue(self: *Scheduler) ?*Fiber {
        if (self.queue_count == 0) {
            return null;
        }

        const fiber = self.queue[self.queue_head];

        self.queue_head = (self.queue_head + 1) % MAX_FIBERS;
        self.queue_count -= 1;

        return fiber;
    }

    pub fn do_it(self: *Scheduler) void {
        while (self.queue_count > 0) {
            const fiber = self.dequeue() orelse break;

            self.current_fiber = fiber;

            // Save the scheduler's current context and
            // switch directly into the fiber.
            swap_context(
                &self.scheduler_context,
                fiber.get_context(),
            );

            // Execution returns here after fiber_exit() or yield().
            self.current_fiber = null;
        }

        // The queue is empty, so every fiber has called fiber_exit():
        // their slots can be reused by later spawn() calls.
        self.fiber_count = 0;
    }

    /// Pause the running fiber and let the others run. The fiber goes to the
    /// back of the run queue and resumes directly after this call.
    pub fn yield(self: *Scheduler) void {
        // Outside a fiber there is nothing to pause.
        const fiber = self.current_fiber orelse return;

        // Queue first, so the scheduler will find this fiber again...
        self.enqueue(fiber);

        // ...then save *this fiber's* state into its own context and jump
        // back into do_it(). When do_it() later calls swap_context() with
        // fiber.get_context(), execution continues right here.
        swap_context(
            fiber.get_context(),
            &self.scheduler_context,
        );
    }

    pub fn fiber_exit(self: *Scheduler) noreturn {
        self.current_fiber = null;

        // Return to the scheduler context saved by swap_context().
        set_context(&self.scheduler_context);

        unreachable;
    }

    pub fn get_data(self: *Scheduler) ?*anyopaque {
        if (self.current_fiber) |fiber| {
            return fiber.get_data();
        }

        return null;
    }
};

pub var s = Scheduler{};

pub fn spawn(
    function: *const fn () void,
    data: ?*anyopaque,
) void {
    s.spawn(function, data);
}

pub fn do_it() void {
    s.do_it();
}

pub fn yield() void {
    s.yield();
}

pub fn fiber_exit() noreturn {
    s.fiber_exit();
}

pub fn get_data() ?*anyopaque {
    return s.get_data();
}

/// Typed version of get_data(): `const p = get_data_as(i32).?;`
pub fn get_data_as(comptime T: type) ?*T {
    const p = get_data() orelse return null;
    return @ptrCast(@alignCast(p));
}