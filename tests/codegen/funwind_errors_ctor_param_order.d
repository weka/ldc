// When a constructor that takes a by-value parameter with a destructor raises, its fields are
// destroyed before the parameter, as the stock compiler destroys them for an Exception; with
// -funwind-errors the same order holds for an Error, also in a nothrow constructor. A constructor
// without such a parameter destroys only its fields.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

// The destructions so far, in order: 'f' for a field, 'p' for a parameter.
__gshared char[8] log;
__gshared size_t logged;

// Appends one destruction to the log.
void record(char c) nothrow @nogc { log[logged++] = c; }

// Returns the destructions logged since the last call, and clears the log.
string takeLog() nothrow
{
    auto s = log[0 .. logged].idup;
    logged = 0;
    return s;
}

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// A by-value parameter that logs its destruction.
struct Param
{
    int v = 1;
    ~this() nothrow @nogc { record('p'); }
}

// A field that logs its destruction once the constructor has set it.
struct Field
{
    int v;
    ~this() nothrow @nogc
    {
        if (v != 0)
            record('f');
    }
}

// A constructor that throws an Exception after setting its field.
struct ThrowsException
{
    Field f;
    this(Param p) { f.v = 1; throw new Exception("x"); }
}

// A constructor that throws an Error after setting its field.
struct ThrowsError
{
    Field f;
    this(Param p) { f.v = 1; throw new Error("x"); }
}

// A nothrow constructor that raises an Error after setting its field.
struct NothrowRaises
{
    Field f;
    this(Param p) nothrow { f.v = 1; cast(void) boom(null, 0); }
}

// A constructor without a by-value parameter that throws an Exception, or raises an Error, after
// setting its field.
struct NoParam
{
    Field f;
    this(bool error)
    {
        f.v = 1;
        if (error)
            cast(void) boom(null, 0);
        else
            throw new Exception("x");
    }
}

void main()
{
    // An Exception destroys the field, then the parameter, with or without the flag.
    try { auto s = ThrowsException(Param()); } catch (Exception) {}
    assert(takeLog() == "fp");

    // Without the flag, an Error skips the stock field cleanup but still runs the parameter's
    // try/finally.
    version (UnwindErrors)
        enum errorLog = "fp";
    else
        enum errorLog = "p";
    try { auto s = ThrowsError(Param()); } catch (Error) {}
    assert(takeLog() == errorLog);

    // Without the flag, a nothrow constructor has no cleanup for an Error.
    version (UnwindErrors)
        enum nothrowLog = "fp";
    else
        enum nothrowLog = "";
    try { auto s = NothrowRaises(Param()); } catch (Error) {}
    assert(takeLog() == nothrowLog);

    // A constructor without a by-value parameter destroys only its field.
    try { auto s = NoParam(false); } catch (Exception) {}
    assert(takeLog() == "f");
    version (UnwindErrors)
        enum noParamErrorLog = "f";
    else
        enum noParamErrorLog = "";
    try { auto s = NoParam(true); } catch (Error) {}
    assert(takeLog() == noParamErrorLog);
}
