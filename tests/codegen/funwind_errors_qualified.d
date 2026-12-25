// With -funwind-errors, a generated postblit whose later field raises destroys the fields with a
// postblit already copied also when they are const or immutable, a constructor that raises
// destroys a shared field, and the code compiles under -preview=nosharedaccess.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -preview=nosharedaccess -run %s
// RUN: %ldc -preview=nosharedaccess -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -preview=nosharedaccess -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// Destructor calls on parts that hold a value (id != 0).
__gshared int destroyed;

// The id whose postblit raises an Error.
__gshared int failAt = -1;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// A part whose postblit raises when its id is failAt.
struct Part
{
    int id;
    this(this) nothrow { if (id == failAt) cast(void) boom(null, 0); }
    ~this() nothrow @nogc { if (id != 0) destroyed++; }
}

// A part with a destructor and no postblit, so it can be a shared field.
struct Plain
{
    int id;
    ~this() nothrow @nogc { if (id != 0) destroyed++; }
}

// Qualified fields copied before the last one, whose postblit raises. The shared field has no
// postblit, so the generated postblit leaves it alone, as stock D does.
struct Qualified
{
    const Part c;
    immutable Part i;
    shared Plain s;
    Part last;
}

// A shared field set before the constructor raises.
struct SharedCtor
{
    shared Plain s;
    this(int id) nothrow
    {
        (cast(Plain*) &s).id = id;
        cast(void) boom(null, 0);
    }
}

void main()
{
    auto q = Qualified(const Part(1), immutable Part(2), shared Plain(3), Part(4));
    failAt = 4;
    try { Qualified copy = q; } catch (Error) {}
    assert(destroyed == 2 * expected, "qualified fields");
    failAt = -1;

    destroyed = 0;
    try { auto sc = SharedCtor(5); } catch (Error) {}
    assert(destroyed == expected, "shared field in a constructor");
}
