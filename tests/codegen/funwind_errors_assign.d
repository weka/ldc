// With -funwind-errors, an assignment that raises an Error destroys each temporary it built exactly
// once: the by-value right-hand side of a user opAssign that raises, the old value in a generated
// swap-based opAssign whose destructor raises (its fields are still destroyed), and the fields
// already copied when the copy for a built-in assignment raises, which leaves the target unchanged.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// Destructor calls on parts that hold a value (id != 0).
__gshared int destroyed;

// The id whose postblit or destructor raises an Error.
__gshared int failAt;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// A part whose postblit raises when its id is failAt.
struct Part
{
    int id;
    this(this) nothrow { if (id == failAt) cast(void) boom(null, 0); }
    ~this() nothrow @nogc { if (id != 0) destroyed++; }
}

// A struct with a user opAssign that takes its right-hand side by value and raises.
struct UserAssign
{
    Part p;
    void opAssign(UserAssign rhs) nothrow { cast(void) boom(null, 0); }
}

// A struct whose destructor raises when its id is failAt; its generated opAssign swaps in the new
// value and destroys the old one.
struct DtorRaises
{
    Part field;
    int id;
    ~this() nothrow { if (id == failAt) cast(void) boom(null, 0); }
}

// Two fields copied by a generated postblit; the second may raise.
struct TwoParts
{
    Part a;
    Part b;
}

// Resets the counters before a case.
void reset(int fail) { destroyed = 0; failAt = fail; }

void main()
{
    reset(-1);
    UserAssign u;
    try u = UserAssign(Part(1)); catch (Error) {}
    assert(destroyed == expected, "user opAssign: right-hand side");

    reset(-1);
    auto d = DtorRaises(Part(1), 1);
    failAt = 1;
    try d = DtorRaises(Part(2), 2); catch (Error) {}
    // The old value's field is destroyed; the new value is in place.
    assert(destroyed == expected, "generated opAssign: old value");
    assert(d.id == 2 && d.field.id == 2, "generated opAssign: new value");
    failAt = -1;

    auto target = TwoParts(Part(1), Part(2));
    auto source = TwoParts(Part(3), Part(4));
    reset(4);
    try target = source; catch (Error) {}
    assert(destroyed == expected, "built-in assignment: copied field");
    assert(target.a.id == 1 && target.b.id == 2, "built-in assignment: target unchanged");

    // Without an Error the old value is destroyed once.
    reset(-1);
    target = source;
    assert(destroyed == 2, "no Error");
}
