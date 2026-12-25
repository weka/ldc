// With -funwind-errors, by-value arguments built before a later argument raises an Error are each
// destroyed exactly once, in reverse order: several arguments, a copied lvalue, a bitwise copy of an
// lvalue whose type has only a destructor, elements of tuples, a static array, a stock-lowered
// argument before an Exception-throwing one, struct constructor and `new` calls, nested calls and
// loops. A ref or out argument is not destroyed. Without an Error each argument is destroyed once, by the callee.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

__gshared int constructed, destroyed;
__gshared int[8] destroyOrder;

// A struct that counts its constructions, copies and destructions.
struct Counted
{
    int id;
    this(int id) nothrow @nogc { this.id = id; constructed++; }
    this(this) nothrow @nogc { constructed++; }
    ~this() nothrow @nogc
    {
        if (id != 0)
        {
            destroyOrder[destroyed % destroyOrder.length] = id;
            destroyed++;
        }
    }
}

// A struct with a destructor and no postblit or copy constructor, so passing an lvalue by value
// copies it bit for bit; its initial value is not zero.
struct DtorOnly
{
    int id = -1;
    ~this() nothrow @nogc { destroyOrder[destroyed % destroyOrder.length] = id; destroyed++; }
}

// A struct without a destructor and the layout of DtorOnly, which a cast reinterprets.
struct Plain
{
    int id;
}

// A DtorOnly passed in memory.
struct LargeDtorOnly
{
    DtorOnly part;
    int[40] pad;
}

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// Returns its argument, and throws an Exception when asked to.
int mayThrow(bool doThrow, int x) { if (doThrow) throw new Exception("thrown"); return x; }

void takeTwo(Counted a, Counted b, int x) nothrow @nogc {}
void takeArray(Counted[2] a, int x) nothrow @nogc {}
void takeAfterThrowing(Counted a, int x, int y) nothrow @nogc {}
int takeAndReturn(Counted a, int x) nothrow @nogc { return x; }
void takeRefOut(ref Counted a, out Counted b, int x) nothrow @nogc {}

void takeDtorOnly(DtorOnly a, DtorOnly b, int x) nothrow @nogc {}
void takeLargeDtorOnly(LargeDtorOnly a, int x) nothrow @nogc {}
void takeDtorOnlyArray(DtorOnly[2] a, int x) nothrow @nogc {}
void takeRefDtorOnly(ref DtorOnly a, int x) nothrow @nogc {}

// Forward the first element of a variadic parameter, taken by ref and by value.
void forwardRef(T...)(ref T args, int[] a) { takeDtorOnly(args[0], args[0], boom(a, 5)); }
void forwardValue(T...)(T args, int[] a) { takeDtorOnly(args[0], args[0], boom(a, 5)); }

// A global tuple, whose elements no scope destroys.
alias Pair(T...) = T;
__gshared Pair!(DtorOnly, DtorOnly) globalPair;

// Globals passed by ref and out, which no cleanup of the caller owns.
__gshared Counted refTarget, outTarget;

// A struct whose constructor takes a by-value Counted.
struct Holder
{
    int x;
    this(Counted c, int x) nothrow @nogc { this.x = x; }
}

// A class whose constructor takes a by-value Counted.
class Box
{
    this(Counted c, int x) nothrow {}
}

// Resets the counters before a case.
void reset() { constructed = 0; destroyed = 0; destroyOrder[] = 0; }

// Runs a case that raises an Error and checks how many arguments were destroyed.
void check(string what, int expectedDestroyed, void delegate() dg)
{
    reset();
    try dg(); catch (Error) {}
    assert(destroyed == expectedDestroyed, what);
    assert(destroyed <= constructed, what);
}

void main()
{
    int[3] arr;
    int[] a = arr[];

    check("two arguments", 2 * expected, { takeTwo(Counted(1), Counted(2), boom(a, 5)); });
    version (UnwindErrors)
        assert(destroyOrder[0] == 2 && destroyOrder[1] == 1, "reverse order");

    Counted lvalue = Counted(7);
    check("copied lvalue", 2 * expected, { takeTwo(lvalue, Counted(8), boom(a, 5)) ; });
    assert(lvalue.id == 7, "lvalue untouched");

    // The guard destroys the copy: the caller's variable keeps its value until its owner destroys it.
    {
        DtorOnly first, second;
        first.id = 11;
        second.id = 12;
        reset();
        try takeDtorOnly(first, second, boom(a, 5)); catch (Error) {}
        assert(destroyed == 2 * expected, "bitwise copies");
        version (UnwindErrors)
            assert(destroyOrder[0 .. 2] == [12, 11], "bitwise copies, reverse order");
        assert(first.id == 11 && second.id == 12, "bitwise copies, lvalues untouched");

        // A conditional argument is an rvalue when one arm is, but can still name the lvalue.
        reset();
        try takeDtorOnly(a.length == 3 ? first : DtorOnly(16), second, boom(a, 5)); catch (Error) {}
        assert(destroyed == 2 * expected && first.id == 11, "conditional naming an lvalue");

        auto plain = Plain(17);
        reset();
        try takeDtorOnly(cast(DtorOnly) plain, second, boom(a, 5)); catch (Error) {}
        assert(destroyed == 2 * expected && plain.id == 17, "cast of an lvalue");

        reset();
        try takeDtorOnly(*&first, second, mayThrow(true, 1)); catch (Exception) {}
        assert(destroyed == 2, "bitwise copies, Exception");

        reset();
        takeDtorOnly(first, second, boom(a, 0));
        assert(destroyed == 2, "bitwise copies, no Error");

        reset();
        try takeRefDtorOnly(first, boom(a, 5)); catch (Error) {}
        assert(destroyed == 0 && first.id == 11, "ref to a type with only a destructor");

        // The front end marks the elements of a tuple as temporaries, though the caller keeps them.
        reset();
        try forwardRef!DtorOnly(first, a); catch (Error) {}
        assert(destroyed == 2 * expected && first.id == 11, "elements of a ref variadic parameter");

        // The parameter itself is destroyed too, after the two copies of its element.
        reset();
        try forwardValue!DtorOnly(first, a); catch (Error) {}
        assert(destroyed == 3 * expected && first.id == 11, "elements of a by-value variadic parameter");
        version (UnwindErrors)
            assert(destroyOrder[0 .. 3] == [11, 11, 11], "elements of a by-value variadic parameter, values");

        globalPair[0].id = 18;
        reset();
        try takeDtorOnly(globalPair[0], globalPair[1], boom(a, 5)); catch (Error) {}
        assert(destroyed == 2 * expected && globalPair[0].id == 18, "elements of a global tuple");

        LargeDtorOnly large;
        large.part.id = 13;
        reset();
        try takeLargeDtorOnly(large, boom(a, 5)); catch (Error) {}
        assert(destroyed == expected && large.part.id == 13, "bitwise copy in memory");

        DtorOnly[2] pair;
        pair[0].id = 14;
        pair[1].id = 15;
        reset();
        try takeDtorOnlyArray(pair, boom(a, 5)); catch (Error) {}
        assert(destroyed == 2 * expected, "bitwise copy of a static array");
        assert(pair[0].id == 14 && pair[1].id == 15, "bitwise copy of a static array, lvalue untouched");
        reset();
    }
    assert(destroyed == 5, "each lvalue destroyed once by its owner");

    check("static array", 2 * expected, { takeArray([Counted(1), Counted(2)], boom(a, 5)); });

    // The Exception-throwing argument makes the front end build a gated temporary for the first.
    check("before an Exception-throwing argument", expected,
        { takeAfterThrowing(Counted(1), mayThrow(false, 1), boom(a, 5)); });

    check("struct constructor", expected, { auto h = Holder(Counted(1), boom(a, 5)); });
    check("new class", expected, { auto b = new Box(Counted(1), boom(a, 5)); });
    check("nested call", 3 * expected,
        { takeTwo(Counted(1), Counted(2), takeAndReturn(Counted(3), boom(a, 5))); });

    // A ref or out argument is not the callee's to destroy.
    refTarget = Counted(4);
    outTarget = Counted(5);
    check("ref and out", 0, { takeRefOut(refTarget, outTarget, boom(a, 5)); });
    assert(refTarget.id == 4 && outTarget.id == 5, "ref and out untouched");

    reset();
    foreach (i; 0 .. 3)
    {
        try takeTwo(Counted(1), Counted(2), boom(a, i == 2 ? 5 : 0)); catch (Error) {}
    }
    assert(destroyed == 4 + 2 * expected, "loop");

    // An Exception destroys the earlier argument once, with or without the flag.
    reset();
    try takeAfterThrowing(Counted(1), mayThrow(true, 1), 0); catch (Exception) {}
    assert(destroyed == 1, "Exception");

    // Without an Error each argument is destroyed once, by the callee.
    reset();
    takeTwo(Counted(1), Counted(2), boom(a, 0));
    takeArray([Counted(1), Counted(2)], boom(a, 0));
    assert(destroyed == 4 && constructed == 4, "no Error");
}
