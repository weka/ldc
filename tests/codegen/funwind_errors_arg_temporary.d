// With -funwind-errors, by-value arguments evaluated before an expression temporary of a later
// argument are destroyed exactly once, and so is the temporary: by the callee and the end of the
// full expression without an Error, and by the unwinding when a later argument raises one.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// The numbers of Counted values built and destroyed, and of Temporary values destroyed.
__gshared int constructed, destroyed, temporariesDestroyed;

// A struct that counts its constructions, copies and destructions.
struct Counted
{
    int id;
    this(int id) nothrow @nogc { this.id = id; constructed++; }
    this(this) nothrow @nogc { constructed++; }
    ~this() nothrow @nogc { if (id != 0) destroyed++; }
}

// An expression temporary that counts its destructions.
struct Temporary
{
    int value;
    ~this() nothrow @nogc { if (value != 0) temporariesDestroyed++; }
}

// Returns a Temporary, whose destructor runs at the end of the caller's full expression.
Temporary makeTemporary() nothrow @nogc { return Temporary(1); }

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

void takeTwo(Counted a, Counted b, int x) nothrow @nogc {}
void takeTwoMore(Counted a, Counted b, int x, int y) nothrow @nogc {}

// Resets the counters before a case.
void reset() { constructed = 0; destroyed = 0; temporariesDestroyed = 0; }

void main()
{
    int[3] arr;
    int[] a = arr[];

    // Without an Error the callee destroys each argument once, and the full expression the
    // temporary once.
    reset();
    takeTwo(Counted(1), Counted(2), makeTemporary().value);
    assert(destroyed == 2 && constructed == 2, "no Error: arguments");
    assert(temporariesDestroyed == 1, "no Error: temporary");

    // A later argument raises: the arguments and the temporary are each destroyed once. The
    // temporary's cleanup runs without the flag too.
    reset();
    try takeTwoMore(Counted(1), Counted(2), makeTemporary().value, boom(a, 5)); catch (Error) {}
    assert(destroyed == 2 * expected && destroyed <= constructed, "Error: arguments");
    assert(temporariesDestroyed == 1, "Error: temporary");

    // Without an Error, the same call in a loop destroys every value once per iteration.
    reset();
    foreach (i; 0 .. 3)
        takeTwoMore(Counted(1), Counted(2), makeTemporary().value, boom(a, 0));
    assert(destroyed == 6 && constructed == 6, "loop: arguments");
    assert(temporariesDestroyed == 3, "loop: temporary");
}
