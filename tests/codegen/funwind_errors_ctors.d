// With -funwind-errors, each field built by a constructor is destroyed exactly once when an Error
// unwinds through it: a constructor or copy constructor that raises before it sets any field
// destroys only .init fields, a copy constructor that raises after building some fields destroys
// them, also when it copies an argument, a return value or a static-array element, and a delegating
// constructor destroys each field once whether the inner constructor raises or the outer body
// raises after the inner call returns. Without an Error every field is destroyed once.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// Destructor calls on built parts (id != 0) and on .init parts (id == 0).
__gshared int destroyed, destroyedInit;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// A field that counts its destructions; id 0 is its .init state.
struct Part
{
    int id;
    ~this() nothrow @nogc
    {
        if (id != 0)
            destroyed++;
        else
            destroyedInit++;
    }
}

// A constructor that raises before it sets any field.
struct RaisesFirst
{
    Part a;
    Part b;
    this(int[] arr) nothrow { cast(void) boom(arr, 5); a.id = 1; }
}

// A copy constructor that raises before it sets any field, or after setting the first one.
struct CopyRaises
{
    Part a;
    Part b;
    bool raiseFirst;
    bool raiseLater;
    this(int id) nothrow { a.id = id; b.id = id; }
    this(ref return scope CopyRaises o) nothrow
    {
        if (o.raiseFirst)
            cast(void) boom(null, 0);
        a.id = o.a.id;
        if (o.raiseLater)
            cast(void) boom(null, 0);
        b.id = o.b.id;
    }
}

// Takes a CopyRaises by value.
void takeCopy(CopyRaises c) nothrow {}

// Returns a copy of a global CopyRaises, which runs its copy constructor.
__gshared CopyRaises global;
CopyRaises returnCopy() nothrow { return global; }

// A struct whose two-argument constructor builds both fields, and whose one-argument constructor
// delegates to it and raises after it returns when asked.
struct Delegating
{
    Part a;
    Part b;
    this(int id, bool raise) nothrow
    {
        a.id = id;
        b.id = id;
        if (raise)
            cast(void) boom(null, 0);
    }
    this(int id, int[] arr) nothrow
    {
        this(id, false);
        cast(void) boom(arr, 5);
    }
    this(int id) nothrow
    {
        this(id, true);
    }
}

// A class whose one-argument constructor delegates to its two-argument one.
class DelegatingClass
{
    Part a;
    this(int id, bool raise) nothrow
    {
        a.id = id;
        if (raise)
            cast(void) boom(null, 0);
    }
    this(int id) nothrow { this(id, true); }
}

// Resets the counters before a case.
void reset() { destroyed = 0; destroyedInit = 0; }

void main()
{
    int[3] arr;

    reset();
    try { auto r = RaisesFirst(arr[]); } catch (Error) {}
    assert(destroyed == 0, "constructor raises first: built parts");
    assert(destroyedInit == 2 * expected, "constructor raises first: .init parts");

    auto src = CopyRaises(1);
    src.raiseFirst = true;
    reset();
    try { CopyRaises c = src; } catch (Error) {}
    assert(destroyed == 0, "copy constructor raises first: built parts");
    assert(destroyedInit == 2 * expected, "copy constructor raises first: .init parts");

    src.raiseFirst = false;
    src.raiseLater = true;
    reset();
    try { CopyRaises c = src; } catch (Error) {}
    assert(destroyed == expected, "copy constructor raises later");

    reset();
    try takeCopy(src); catch (Error) {}
    assert(destroyed == expected, "copy constructor for an argument");

    global = CopyRaises(1);
    global.raiseLater = true;
    reset();
    try { auto c = returnCopy(); } catch (Error) {}
    assert(destroyed == expected, "copy constructor for a return value");

    CopyRaises[2] srcArray = [CopyRaises(2), CopyRaises(1)];
    srcArray[1].raiseLater = true;
    reset();
    try { CopyRaises[2] c = srcArray; } catch (Error) {}
    // The first element is copied and then destroyed, the second destroys its first field.
    assert(destroyed == 3 * expected, "copy constructor for a static-array copy");

    reset();
    try { auto d = Delegating(1); } catch (Error) {}
    assert(destroyed == 2 * expected, "delegating constructor: inner raises");
    assert(destroyedInit == 0, "delegating constructor: inner raises, .init parts");

    reset();
    try { auto d = Delegating(1, arr[]); } catch (Error) {}
    assert(destroyed == 2 * expected, "delegating constructor: outer raises after inner");
    assert(destroyedInit == 0, "delegating constructor: outer raises after inner, .init parts");

    reset();
    try { auto d = new DelegatingClass(1); } catch (Error) {}
    assert(destroyed == expected, "delegating class constructor");
    assert(destroyedInit == 0, "delegating class constructor: .init parts");

    // Without an Error every field is destroyed once, by the owner's destructor.
    src.raiseLater = false;
    reset();
    {
        CopyRaises c = src;
        auto d = Delegating(1, false);
    }
    assert(destroyed == 4, "no Error");
}
