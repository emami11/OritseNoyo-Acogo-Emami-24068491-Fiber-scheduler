# Advanced Systems Programming — Fiber Scheduler

## Task 1: Context Switching and Fibers

This task demonstrates low-level execution context switching and the
creation of simple fibers using the context-switching functions provided
by the module.

The supplied context implementation is provided in:

    /opt/asp/context.h
    /opt/asp/libcontext.a

The programs in this task use `get_context()` and `set_context()` to save
and restore CPU execution contexts.

---

## Files

### `src/task1_context.zig`

This program demonstrates basic context switching.

It:

1. Creates a `Context`.
2. Saves the current execution context using `get_context()`.
3. Prints a message.
4. Uses a volatile variable to ensure the compiler does not optimise
   away the context-switching behaviour.
5. Restores the saved context using `set_context()`.
6. Prints the message a second time.

Expected output:

    a message
    a message

### `src/task1_fibers.zig`

This program extends the context-switching example into two simple fibers.

It creates:

- a `foo` fiber with its own 4096-byte stack;
- a `goo` fiber with its own separate 4096-byte stack.

Each fiber has its own `Context`.

For each fiber:

- `RIP` is set to the fiber's entry function;
- `RSP` is set to the top of its stack;
- the stack is aligned to a 16-byte boundary;
- 128 bytes are reserved for the System V AMD64 red zone.

The scheduler first transfers control to `foo`. When `foo` finishes,
`fiber_exit()` restores the scheduler context. The scheduler then
transfers control to `goo`. Once `goo` finishes, control returns to the
scheduler and the program terminates.

Expected output:

    you called foo
    you called goo
    Both fibers have finished.

---

## Building and Running

The programs must be linked against the context library supplied by
the module.

From the project root:

    zig run src/task1_context.zig -L/opt/asp -lcontext

and:

    zig run src/task1_fibers.zig -L/opt/asp -lcontext

---

## Testing

The Task 1 programs were tested using the commands above.

### Context switching test

Command:

    zig run src/task1_context.zig -L/opt/asp -lcontext

Result:

    a message
    a message

### Fiber test

Command:

    zig run src/task1_fibers.zig -L/opt/asp -lcontext

Result:

    you called foo
    you called goo
    Both fibers have finished.

Both programs terminate normally after producing the expected output.
