// Under -revert=dtorfields, -funwind-errors leaves a constructor's fields alone when an Error or
// an Exception leaves it, as the stock compiler does, and still destroys the fields a generated
// postblit copied before a later field's postblit raised.

// The flagged run compiles druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -revert=dtorfields -run %s
// RUN: %ldc -revert=dtorfields -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// Destructor calls on built parts (id != 0) and on .init parts (id == 0).
__gshared int destroyed, destroyedInit;

// The id whose postblit raises, or 0 for none.
__gshared int failAt;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// A field that counts its destructions; id 0 is its .init state. Its postblit raises when its id
// is failAt.
struct Part
{
    int id;
    this(this) nothrow { if (id == failAt) cast(void) boom(null, 0); }
    ~this() nothrow @nogc
    {
        if (id != 0)
            destroyed++;
        else
            destroyedInit++;
    }
}

// A nothrow constructor that raises after it sets the first of two fields.
struct NothrowCtor
{
    Part a;
    Part b;
    this(int[] arr) nothrow { a.id = 1; cast(void) boom(arr, 5); }
}

// A throwing constructor that raises an Error, or throws an Exception, after it sets a field.
struct ThrowingCtor
{
    Part a;
    Part b;
    this(int[] arr, bool exception)
    {
        a.id = 1;
        if (exception)
            throw new Exception("ctor");
        cast(void) boom(arr, 5);
    }
}

// Three fields whose generated postblit copies them in order.
struct Triple { Part a, b, c; }

// Resets the counters before a case.
void reset(int fail = 0) { destroyed = 0; destroyedInit = 0; failAt = fail; }

void main()
{
    int[3] arr;

    reset();
    try { auto s = NothrowCtor(arr[]); } catch (Error) {}
    assert(destroyed == 0 && destroyedInit == 0, "nothrow constructor, Error");

    reset();
    try { auto s = ThrowingCtor(arr[], false); } catch (Error) {}
    assert(destroyed == 0 && destroyedInit == 0, "throwing constructor, Error");

    reset();
    try { auto s = ThrowingCtor(arr[], true); } catch (Exception) {}
    assert(destroyed == 0 && destroyedInit == 0, "throwing constructor, Exception");

    // The generated postblit's cleanup doesn't depend on dtorfields.
    Triple t = Triple(Part(1), Part(2), Part(3));
    reset(3);
    try { Triple copy = t; } catch (Error) {}
    assert(destroyed == 2 * expected, "postblit: built parts");
    assert(destroyedInit == 0, "postblit: .init parts");
}
