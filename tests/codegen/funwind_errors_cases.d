// With -funwind-errors, cleanups run when an Error unwinds through nothrow code in the cases the
// front end lowers differently: a try/finally it already keeps, an expression temporary, a by-value
// parameter, an argument built before a later argument raises, nested scopes (inner first), and
// Errors raised inside a cleanup.
// An argument passed without an Error, also before a lazy argument, is destroyed exactly once.
// A bounds check in the cleanup's own frame, a returned local and scope(failure) already run their
// cleanups without the flag. The caught object is the one thrown, has a trace and has no chain.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

__gshared int keptFinallyCleanups, boundsCheckCleanups, temporaryDtors, parameterDtors;
__gshared int scopeFailureCleanups, outerCleanups;

int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

class CustomError : Error
{
    this(string msg) { super(msg); }
}

class CustomException : Exception
{
    this(string msg) { super(msg); }
}

void throwError() { throw new CustomError("from cleanup"); }
void throwException() { throw new CustomException("in flight"); }
void throwIfAsked(bool asked) { if (asked) throw new CustomException("not raised"); }

// A non-nothrow call keeps the try/finally; the Error comes from the nothrow callee after it.
void keptFinally(int[] a)
{
    scope (exit) keptFinallyCleanups++;
    throwIfAsked(false);
    cast(void) boom(a, a.length);
}

// The out-of-bounds index is checked in this frame, with no call before the failure; its cleanup
// already runs without the flag.
int boundsCheckInFrame(int[] a) nothrow @nogc
{
    scope (exit) boundsCheckCleanups++;
    return a[a.length];
}

struct Temporary
{
    int value;
    ~this() nothrow @nogc { temporaryDtors++; }
}

Temporary makeTemporary() nothrow @nogc { return Temporary(1); }

// The temporary returned by makeTemporary() lives until the end of the full expression.
int temporaryInExpression(int[] a) nothrow @nogc
{
    return makeTemporary().value + boom(a, a.length);
}

struct Parameter
{
    int value;
    ~this() nothrow @nogc { parameterDtors++; }
}

int byValueParameter(Parameter p, int[] a) nothrow @nogc
{
    return p.value + boom(a, a.length);
}

__gshared int returnedDtors;

struct Returned
{
    int value;
    ~this() nothrow @nogc { returnedDtors++; }
}

// The local is constructed in place of the return value; the front end already destroys it when
// an Error unwinds, without the flag.
Returned returnedLocal(int[] a) nothrow @nogc
{
    Returned r;
    r.value = boom(a, a.length);
    return r;
}

__gshared int argumentDtors;

struct Argument
{
    int value;
    ~this() nothrow @nogc { argumentDtors++; }
}

void takeArgument(Argument a, int x) nothrow @nogc {}

// The first argument is constructed before the second raises an Error.
void argumentBeforeRaise(int[] a) nothrow @nogc
{
    takeArgument(Argument(1), boom(a, a.length));
}

__gshared int lazyArgumentDtors;

struct LazyArgument
{
    int value;
    ~this() nothrow @nogc { lazyArgumentDtors++; }
}

// Takes ownership of its first argument, then evaluates the lazy one.
void takeLazy(LazyArgument a, lazy int x) { cast(void) x; }

// The order in which the cleanups of nested scopes run.
__gshared int[3] nestedOrder;
__gshared size_t nestedCount;

// Raises inside three nested scopes, each with a scope(exit).
void nestedScopes(int[] a) nothrow @nogc
{
    scope (exit) nestedOrder[nestedCount++] = 1;
    {
        scope (exit) nestedOrder[nestedCount++] = 2;
        {
            scope (exit) nestedOrder[nestedCount++] = 3;
            cast(void) boom(a, a.length);
        }
    }
}

int withScopeFailure(int[] a) nothrow @nogc
{
    scope (failure) scopeFailureCleanups++;
    return boom(a, a.length);
}

// The inner cleanup raises a CustomError while an Exception is in flight; the outer cleanup still runs.
void errorFromCleanupOverException() nothrow
{
    scope (exit) outerCleanups++;
    scope (exit) (cast(void function() nothrow) &throwError)();
    (cast(void function() nothrow) &throwException)();
}

// The same as errorFromCleanupOverException without nothrow, so its cleanups run today.
void errorFromCleanupOverExceptionThrowing()
{
    scope (exit) (cast(void function() nothrow) &throwError)();
    throwException();
}

// The inner cleanup raises a CustomError while a RangeError is in flight.
int errorFromCleanupOverError(int[] a) nothrow
{
    scope (exit) (cast(void function() nothrow) &throwError)();
    return boom(a, a.length);
}

// The same as errorFromCleanupOverError without nothrow, so its cleanup runs today.
int errorFromCleanupOverErrorThrowing(int[] a)
{
    scope (exit) throwError();
    return boom(a, a.length);
}

__gshared Error thrownError;

void throwStoredError() { throw thrownError; }

// Raises thrownError through a nothrow frame that has a cleanup.
void rethrowsStoredError() nothrow
{
    scope (exit) outerCleanups += 0;
    (cast(void function() nothrow) &throwStoredError)();
}

Throwable caught(void delegate() dg)
{
    try
        dg();
    catch (Throwable t)
        return t;
    return null;
}

void main()
{
    int[3] arr;

    cast(void) caught({ keptFinally(arr[]); });
    assert(keptFinallyCleanups == expected, "kept try/finally");

    cast(void) caught({ cast(void) boundsCheckInFrame(arr[]); });
    assert(boundsCheckCleanups == 1, "bounds check in frame runs with and without the flag");

    cast(void) caught({ cast(void) temporaryInExpression(arr[]); });
    assert(temporaryDtors == expected, "expression temporary");

    cast(void) caught({ cast(void) byValueParameter(Parameter(1), arr[]); });
    assert(parameterDtors == expected, "by-value parameter");

    cast(void) caught({ cast(void) returnedLocal(arr[]); });
    assert(returnedDtors == 1, "returned local runs with and without the flag");

    cast(void) caught({ argumentBeforeRaise(arr[]); });
    assert(argumentDtors == expected, "argument constructed before a raising argument");

    takeArgument(Argument(2), 0);
    assert(argumentDtors == expected + 1, "argument passed without an Error");

    takeLazy(LazyArgument(1), 2);
    assert(lazyArgumentDtors == 1, "argument before a lazy argument");

    cast(void) caught({ nestedScopes(arr[]); });
    version (UnwindErrors)
        assert(nestedOrder == [3, 2, 1], "nested scopes, inner first");
    else
        assert(nestedCount == 0, "nested scopes");

    cast(void) caught({ cast(void) withScopeFailure(arr[]); });
    assert(scopeFailureCleanups == 1, "scope(failure) runs with and without the flag");

    // The object caught is the one thrown, with a trace and no chain.
    thrownError = new CustomError("stored");
    auto identity = caught({ rethrowsStoredError(); });
    assert(identity is thrownError, "identity");
    assert(identity.info !is null, "trace");
    assert(identity.next is null, "no chain");

    version (UnwindErrors)
    {
        // An Error from a cleanup over an in-flight Exception ends as it does in a throwing function.
        auto expectedOverException = caught({ errorFromCleanupOverExceptionThrowing(); });
        auto overException = caught({ errorFromCleanupOverException(); });
        assert(typeid(overException) is typeid(expectedOverException), "Error over Exception: class");
        auto bypassed = (cast(Error) overException).bypassedException;
        auto expectedBypassed = (cast(Error) expectedOverException).bypassedException;
        assert((bypassed is null) == (expectedBypassed is null), "Error over Exception: bypassedException");
        assert(outerCleanups == 1, "outer cleanup after an Error from an inner cleanup");

        // An Error from a cleanup over an in-flight Error chains as it does in a throwing function.
        auto expectedOverError = caught({ cast(void) errorFromCleanupOverErrorThrowing(arr[]); });
        auto overError = caught({ cast(void) errorFromCleanupOverError(arr[]); });
        assert(typeid(overError) is typeid(expectedOverError), "Error over Error: class");
        assert((overError.next is null) == (expectedOverError.next is null), "Error over Error: next");
        if (overError.next !is null)
            assert(typeid(overError.next) is typeid(expectedOverError.next), "Error over Error: next class");
    }
}
