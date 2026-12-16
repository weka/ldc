// An Error raised below nothrow frames skips their cleanups by default;
// -funwind-errors runs them (local dtor, scope(exit), postblit and ctor field cleanup).

// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors -run %s

__gshared int dtors, scopeExits, postblitCleanups, ctorFieldCleanups;

struct S
{
    int id;
    ~this() nothrow @nogc { dtors++; }
}

int boom(int[] a, size_t i) nothrow @nogc { return a[i]; } // RangeError when out of bounds

int mid(int[] a, size_t i) nothrow @nogc
{
    auto s = S(1);
    scope (exit) scopeExits++;
    return boom(a, i) + s.id;
}

// second field's postblit raises an Error after the first was copied
struct P1 { int x; this(this) nothrow @nogc {} ~this() nothrow @nogc { postblitCleanups++; } }
struct P2 { int[] a; this(this) nothrow @nogc { cast(void) boom(a, 5); } }
struct Pair { P1 p1; P2 p2; }

// ctor raises an Error after a field was constructed
struct F { ~this() nothrow @nogc { ctorFieldCleanups++; } }
struct C { F f; int[] a; this(int[] a) nothrow @nogc { this.a = a; cast(void) boom(a, 5); } }

void main()
{
    int[3] arr;
    try { cast(void) mid(arr[], 5); } catch (Error e) {}

    Pair p;
    p.p2.a = arr[];
    try { Pair q = p; } catch (Error e) {}

    try { auto c = C(arr[]); } catch (Error e) {}

    version (UnwindErrors)
        enum expected = 1;
    else
        enum expected = 0;
    assert(dtors == expected);
    assert(scopeExits == expected);
    assert(postblitCleanups == expected);
    assert(ctorFieldCleanups == expected);
}
