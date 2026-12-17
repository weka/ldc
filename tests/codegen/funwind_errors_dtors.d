// With -funwind-errors, the rest of a destruction still runs when a destructor raises an Error: a
// struct's fields after its own destructor raises, the remaining fields in reverse declaration
// order after a field's destructor raises, the remaining elements of a static array, and a class's
// struct fields and base class after its destructor raises. The same holds when a destructor throws
// an Exception.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag; rt.lifetime brings the class finalization that continues with
// the base classes.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors -I%runtimedir/src %runtimedir/src/rt/unwind_errors.d %runtimedir/src/rt/lifetime.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors -I%runtimedir/src %runtimedir/src/rt/unwind_errors.d %runtimedir/src/rt/lifetime.d -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// The ids of the parts destroyed, in order.
__gshared int[8] order;
__gshared size_t orderLength;

// The id whose destructor raises an Error.
__gshared int failAt;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// A part that records its destruction and raises when its id is failAt.
struct Part
{
    int id;
    ~this() nothrow
    {
        if (id == 0)
            return;
        order[orderLength++] = id;
        if (id == failAt)
            cast(void) boom(null, 0);
    }
}

// A struct whose own destructor raises before its fields are destroyed.
struct OwnDtorRaises
{
    Part a;
    Part b;
    ~this() nothrow { cast(void) boom(null, 0); }
}

// Three fields, destroyed in reverse declaration order.
struct ThreeParts
{
    Part a;
    Part b;
    Part c;
}

// A base class that records its destruction.
class Base
{
    ~this() nothrow { order[orderLength++] = 100; }
}

// A class whose destructor raises before its struct field and its base class are destroyed.
class Derived : Base
{
    Part p;
    this() nothrow { p.id = 1; }
    ~this() nothrow { cast(void) boom(null, 0); }
}

// A part whose destructor records its destruction and throws an Exception when its id is failAt.
struct ThrowingPart
{
    int id;
    ~this()
    {
        if (id == 0)
            return;
        order[orderLength++] = id;
        if (id == failAt)
            throw new Exception("part");
    }
}

// A struct whose own destructor throws before its fields are destroyed.
struct OwnDtorThrows
{
    ThrowingPart a;
    ThrowingPart b;
    ~this() { throw new Exception("own"); }
}

// Three fields whose destructors can throw, destroyed in reverse declaration order.
struct ThreeThrowingParts
{
    ThrowingPart a;
    ThrowingPart b;
    ThrowingPart c;
}

// A class whose destructor throws before its struct field and its base class are destroyed.
class ThrowingDerived : Base
{
    ThrowingPart p;
    this() { p.id = 1; }
    ~this() { throw new Exception("class"); }
}

// Resets the record before a case.
void reset(int fail) { order[] = 0; orderLength = 0; failAt = fail; }

void main()
{
    reset(-1);
    try { auto s = OwnDtorRaises(Part(1), Part(2)); } catch (Error) {}
    assert(orderLength == 2 * expected, "own destructor raises");

    reset(2);
    try { auto s = ThreeParts(Part(1), Part(2), Part(3)); } catch (Error) {}
    version (UnwindErrors)
        assert(order[0 .. orderLength] == [3, 2, 1], "field destructor raises");
    else
        assert(order[0 .. orderLength] == [3, 2], "field destructor raises");

    reset(2);
    try { Part[3] arr = [Part(1), Part(2), Part(3)]; } catch (Error) {}
    version (UnwindErrors)
        assert(order[0 .. orderLength] == [3, 2, 1], "element destructor raises");
    else
        assert(order[0 .. orderLength] == [3, 2], "element destructor raises");

    // A class destructor that raises passes the Error through the nothrow class finalization,
    // which only the flag makes unwind safely.
    version (UnwindErrors)
    {
        reset(-1);
        auto d = new Derived;
        try destroy(d); catch (Error) {}
        assert(order[0 .. orderLength] == [1, 100], "class destructor raises");
    }

    reset(-1);
    try { auto s = OwnDtorThrows(ThrowingPart(1), ThrowingPart(2)); } catch (Exception) {}
    version (UnwindErrors)
        assert(order[0 .. orderLength] == [2, 1], "own destructor throws");
    else
        assert(orderLength == 0, "own destructor throws");

    reset(2);
    try { auto s = ThreeThrowingParts(ThrowingPart(1), ThrowingPart(2), ThrowingPart(3)); } catch (Exception) {}
    version (UnwindErrors)
        assert(order[0 .. orderLength] == [3, 2, 1], "field destructor throws");
    else
        assert(order[0 .. orderLength] == [3, 2], "field destructor throws");

    reset(2);
    try { ThrowingPart[3] arr = [ThrowingPart(1), ThrowingPart(2), ThrowingPart(3)]; } catch (Exception) {}
    version (UnwindErrors)
        assert(order[0 .. orderLength] == [3, 2, 1], "element destructor throws");
    else
        assert(order[0 .. orderLength] == [3, 2], "element destructor throws");

    // The class finalization turns the Exception into a FinalizeError, which passes through the
    // nothrow class finalization that only the flag makes unwind safely.
    version (UnwindErrors)
    {
        reset(-1);
        auto t = new ThrowingDerived;
        try destroy(t); catch (Error) {}
        assert(order[0 .. orderLength] == [1, 100], "class destructor throws");
    }

    // Without an Error every part is destroyed once.
    reset(-1);
    {
        auto s = ThreeParts(Part(1), Part(2), Part(3));
        Part[2] arr = [Part(4), Part(5)];
    }
    assert(order[0 .. orderLength] == [5, 4, 3, 2, 1], "no Error");
}
