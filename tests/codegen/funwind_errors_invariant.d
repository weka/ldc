// With -funwind-errors, a struct with an invariant keeps the cleanups of its generated postblit and
// destructor chain: a copy that raises an Error destroys exactly the fields already copied, a copy
// that succeeds copies every field, a field destructor that raises leaves the remaining fields
// destroyed, and so does an invariant that raises before the fields are destroyed.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// The ids of the parts destroyed, in order.
__gshared int[32] order;
__gshared size_t orderLength;

// The id whose postblit or destructor raises an Error.
__gshared int failAt;

// Whether the invariants raise an Error.
__gshared bool invariantFails;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// A part that records its destruction, and whose postblit and destructor raise when its id is
// failAt.
struct Part
{
    int id;
    this(this) nothrow { if (id == failAt) cast(void) boom(null, 0); }
    ~this() nothrow
    {
        if (id == 0)
            return;
        order[orderLength++] = id;
        if (id == failAt)
            cast(void) boom(null, 0);
    }
}

// Three fields and an invariant: its generated postblit and destructor call the invariant.
struct Triple
{
    Part a, b, c;
    invariant { if (invariantFails) cast(void) boom(null, 0); }
}

// A static-array field and an invariant.
struct WithArrayField
{
    Part[2] arr;
    Part last;
    invariant {}
}

// Fields, an own destructor and an invariant, so the destructor chain is `__aggrDtor`.
struct WithOwnDtor
{
    Part a, b, c;
    ~this() nothrow { order[orderLength++] = 10; }
    invariant {}
}

// Resets the record before a case.
void reset(int fail) { order[] = 0; orderLength = 0; failAt = fail; invariantFails = false; }

void main()
{
    // Postblit: the third field raises, so the first two copies are destroyed once.
    Triple t = Triple(Part(1), Part(2), Part(3));
    reset(3);
    try { Triple copy = t; } catch (Error) {}
    version (UnwindErrors)
        assert(order[0 .. orderLength] == [2, 1], "postblit raises");
    else
        assert(orderLength == 0, "postblit raises");

    WithArrayField w = WithArrayField([Part(1), Part(2)], Part(3));
    reset(3);
    try { WithArrayField copy = w; } catch (Error) {}
    version (UnwindErrors)
        assert(order[0 .. orderLength] == [2, 1], "postblit array field raises");
    else
        assert(orderLength == 0, "postblit array field raises");

    // Postblit without an Error: every field is copied, and the copy is destroyed once.
    reset(-1);
    { Triple copy = t; }
    assert(order[0 .. orderLength] == [3, 2, 1], "postblit without an Error");

    reset(-1);
    { WithArrayField copy = w; }
    assert(order[0 .. orderLength] == [3, 2, 1], "postblit array field without an Error");

    // `__fieldDtor`: a field destructor raises, and the remaining fields are still destroyed.
    reset(2);
    try { auto s = Triple(Part(1), Part(2), Part(3)); } catch (Error) {}
    version (UnwindErrors)
        assert(order[0 .. orderLength] == [3, 2, 1], "field destructor raises");
    else
        assert(order[0 .. orderLength] == [3, 2], "field destructor raises");

    // `__aggrDtor`: the own destructor runs, then a field destructor raises.
    reset(2);
    try { auto s = WithOwnDtor(Part(1), Part(2), Part(3)); } catch (Error) {}
    version (UnwindErrors)
        assert(order[0 .. orderLength] == [10, 3, 2, 1], "aggregate field destructor raises");
    else
        assert(order[0 .. orderLength] == [10, 3, 2], "aggregate field destructor raises");

    // The invariant raises before the fields are destroyed, and the fields are still destroyed.
    reset(-1);
    try
    {
        auto s = Triple(Part(1), Part(2), Part(3));
        invariantFails = true;
    }
    catch (Error) {}
    assert(orderLength == 3 * expected, "invariant raises in the destructor");
    version (UnwindErrors)
        assert(order[0 .. orderLength] == [3, 2, 1], "invariant raises in the destructor");

    // Without an Error every field is destroyed once.
    reset(-1);
    { auto s = WithOwnDtor(Part(1), Part(2), Part(3)); }
    assert(order[0 .. orderLength] == [10, 3, 2, 1], "no Error");
}
