// With -funwind-errors, by-value arguments built before a later argument raises an Error are each
// destroyed exactly once, in reverse order: several arguments, a copied lvalue, a static array, a
// stock-lowered argument before an Exception-throwing one, struct constructor and `new` calls,
// nested calls and loops. Without an Error each argument is destroyed once, by the callee.

// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors -run %s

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

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// Returns its argument, and throws an Exception when asked to.
int mayThrow(bool doThrow, int x) { if (doThrow) throw new Exception("thrown"); return x; }

void takeTwo(Counted a, Counted b, int x) nothrow @nogc {}
void takeArray(Counted[2] a, int x) nothrow @nogc {}
void takeAfterThrowing(Counted a, int x, int y) nothrow @nogc {}
int takeAndReturn(Counted a, int x) nothrow @nogc { return x; }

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

    check("static array", 2 * expected, { takeArray([Counted(1), Counted(2)], boom(a, 5)); });

    // The Exception-throwing argument makes the front end build a gated temporary for the first.
    check("before an Exception-throwing argument", expected,
        { takeAfterThrowing(Counted(1), mayThrow(false, 1), boom(a, 5)); });

    check("struct constructor", expected, { auto h = Holder(Counted(1), boom(a, 5)); });
    check("new class", expected, { auto b = new Box(Counted(1), boom(a, 5)); });
    check("nested call", 3 * expected,
        { takeTwo(Counted(1), Counted(2), takeAndReturn(Counted(3), boom(a, 5))); });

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
