// With -funwind-errors, an Error raised in a fiber runs every cleanup in the fiber's frames before
// the handler at the fiber's entry point catches it, and unwinding stays on the fiber's stack.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

import core.thread : Fiber;

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// Destructor calls and scope exits in the fiber's frames.
__gshared int dtors, scopeExits;

// The cleanup counts that the fiber's handler saw, or -1 before it runs.
__gshared int dtorsAtHandler = -1, scopeExitsAtHandler = -1;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// A struct whose destructor counts its calls.
struct S
{
    ~this() nothrow @nogc { dtors++; }
}

// Raises with a destructor and a scope(exit) pending.
int work() nothrow @nogc
{
    S s;
    scope (exit) scopeExits++;
    return boom(null, 0);
}

// The fiber's entry point, which handles every Throwable, as the wekapp reactor does.
void fiberMain()
{
    try
        cast(void) work();
    catch (Throwable)
    {
        dtorsAtHandler = dtors;
        scopeExitsAtHandler = scopeExits;
    }
}

void main()
{
    auto fiber = new Fiber(&fiberMain);
    fiber.call();
    assert(fiber.state == Fiber.State.TERM, "fiber finished");
    assert(dtorsAtHandler == expected, "destructor before the handler");
    assert(scopeExitsAtHandler == expected, "scope(exit) before the handler");
}
