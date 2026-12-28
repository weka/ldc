// With -funwind-errors, an Error raised in a D callback that a C function calls unwinds through the
// C frame, which has unwind tables, and the D frames on both sides of it run their cleanups.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc %S/inputs/funwind_errors_callback.c -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d %S/inputs/funwind_errors_callback.c -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d %S/inputs/funwind_errors_callback.c -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// Cleanups run in the callback's frame and in the frame that calls into C.
__gshared int calleeCleanups, callerCleanups;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// Defined in C; calls cb.
extern (C) void funwind_errors_call(void function() nothrow @nogc cb) nothrow @nogc;

// The callback that C calls; raises with a cleanup pending.
extern (C) void callback() nothrow @nogc
{
    scope (exit) calleeCleanups++;
    cast(void) boom(null, 0);
}

// Calls into C with a cleanup pending.
void callsC() nothrow @nogc
{
    scope (exit) callerCleanups++;
    funwind_errors_call(&callback);
}

void main()
{
    try callsC(); catch (Error) {}
    assert(calleeCleanups == expected, "callback frame");
    assert(callerCleanups == expected, "caller frame");
}
