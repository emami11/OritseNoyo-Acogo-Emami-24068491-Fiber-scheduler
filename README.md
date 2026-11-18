# Advanced Systems Programming — Fiber Scheduler

## Task 1: Context Switching and Fibers

This task demonstrates low-level execution context switching and the
creation of simple fibers using the context-switching implementation
supplied with the module.

The supplied context library is stored locally in:

    ct_lib/
    ├── CMakeLists.txt
    ├── context.h
    └── context.s

The assembly implementation provides:

- `get_context()`
- `set_context()`
- `swap_context()`

The Task 1 Zig programs use `get_context()` and `set_context()` to save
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

## Build System

The project uses the Zig build system and the context-switching
assembly supplied by the module.

The `build.zig` file links:

    ct_lib/context.s

directly into the Task 1 executables.

The project uses:

    Zig 0.17.0-dev.2329+1b7a78122

on the UWE `csctcloud` environment.

The module-compatible Zig installation is invoked explicitly using:

    /opt/zig-x86_64-linux-0.17.0-dev.2329+1b7a78122/zig

---

## Building and Running

From the project root, run:

    /opt/zig-x86_64-linux-0.17.0-dev.2329+1b7a78122/zig build context

Expected output:

    a message
    a message

To run the fiber demonstration:

    /opt/zig-x86_64-linux-0.17.0-dev.2329+1b7a78122/zig build fibers

Expected output:

    you called foo
    you called goo
    Both fibers have finished.

---

## Testing

### Context switching test

Command:

    /opt/zig-x86_64-linux-0.17.0-dev.2329+1b7a78122/zig build context

Result:

    a message
    a message

### Fiber test

Command:

    /opt/zig-x86_64-linux-0.17.0-dev.2329+1b7a78122/zig build fibers

Result:

    you called foo
    you called goo
    Both fibers have finished.

Both programs have been tested successfully using the lecturer-supplied
`ct_lib/context.s` through the project's `build.zig`.

---

## Generated Files

The Zig build process creates generated files in:

    .zig-cache/
    zig-out/

These directories are excluded from Git using `.gitignore` and are not
part of the source submission.
