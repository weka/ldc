// With -funwind-errors, a nothrow function's scope(exit) and its scope class's destructor run when a
// Throwable unwinds through it, whether it derives from Error, from Exception or directly from
// Throwable, or is a RangeError raised by an out-of-bounds index.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

struct Cleanups
{
    int scopeExits;
    int dtors;
}

__gshared Cleanups rangeErrorCleanups, errorCleanups, exceptionCleanups, throwableCleanups;

// Counts its destruction in *dtors; a `scope` instance is destroyed when its frame exits.
class Guard
{
    int* dtors;
    this(int* dtors) nothrow @nogc { this.dtors = dtors; }
    ~this() nothrow @nogc { (*dtors)++; }
}

int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// Indexes past the end of a, so a RangeError unwinds through this nothrow frame.
int indexOutOfBounds(int[] a) nothrow @nogc
{
    scope guard = new Guard(&rangeErrorCleanups.dtors);
    scope (exit) rangeErrorCleanups.scopeExits++;
    return boom(a, a.length);
}

class CustomError : Error
{
    this(string msg) { super(msg); }
}

class CustomException : Exception
{
    this(string msg) { super(msg); }
}

class CustomThrowable : Throwable
{
    this(string msg) { super(msg); }
}

void throwError() { throw new CustomError("error"); }
void throwException() { throw new CustomException("exception"); }
void throwThrowable() { throw new CustomThrowable("throwable"); }

// Calls thrower through a pointer cast to nothrow, so the throw unwinds through a nothrow frame.
void callAsNothrow(alias thrower)(ref Cleanups cleanups) nothrow
{
    scope guard = new Guard(&cleanups.dtors);
    scope (exit) cleanups.scopeExits++;
    (cast(void function() nothrow) &thrower)();
}

void main()
{
    int[3] arr;
    try { cast(void) indexOutOfBounds(arr[]); } catch (Throwable) {}
    try { callAsNothrow!throwError(errorCleanups); } catch (Throwable) {}
    try { callAsNothrow!throwException(exceptionCleanups); } catch (Throwable) {}
    try { callAsNothrow!throwThrowable(throwableCleanups); } catch (Throwable) {}

    // Each cleanup runs once with -funwind-errors and is skipped without it.
    version (UnwindErrors)
        enum expected = 1;
    else
        enum expected = 0;

    assert(rangeErrorCleanups.scopeExits == expected, "scope(exit) count wrong for RangeError");
    assert(rangeErrorCleanups.dtors == expected, "Guard destructor count wrong for RangeError");
    assert(errorCleanups.scopeExits == expected, "scope(exit) count wrong for CustomError");
    assert(errorCleanups.dtors == expected, "Guard destructor count wrong for CustomError");
    assert(exceptionCleanups.scopeExits == expected, "scope(exit) count wrong for CustomException");
    assert(exceptionCleanups.dtors == expected, "Guard destructor count wrong for CustomException");
    assert(throwableCleanups.scopeExits == expected, "scope(exit) count wrong for CustomThrowable");
    assert(throwableCleanups.dtors == expected, "Guard destructor count wrong for CustomThrowable");
}
