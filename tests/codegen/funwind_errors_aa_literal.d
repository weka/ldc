// With -funwind-errors, a Throwable raised while an associative-array literal is built leaves a
// pair already in the table to the GC, never destroying it at the raise, and destroys a key whose
// hashing raises an Error or throws an Exception at the raise. A literal built without a raise
// destroys nothing early.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

import core.memory : GC;

// The GC finalizes nothing at exit and, disabled in main, never collects, so the counts hold only
// the destructions at the raise: when the GC finalizes an abandoned table is not deterministic.
extern (C) __gshared string[] rt_options = ["gcopt=cleanup:none"];

version (UnwindErrors)
    enum keyInFlight = 1;
else
    enum keyInFlight = 0;

// Destructor calls per id, for ids 1 to 3; id 0 is the unbuilt state.
__gshared int[4] destroyed;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc @safe { return a[i]; }

// A value whose constructor raises an Error for id 2.
struct Res
{
    int id;
    this(int i) nothrow
    {
        if (i == 2)
            cast(void) boom(null, 0);
        id = i;
    }
    ~this() nothrow @nogc { destroyed[id]++; }
}

// A value whose constructor throws an Exception for id 2.
struct ThrowingRes
{
    int id;
    this(int i)
    {
        if (i == 2)
            throw new Exception("build");
        id = i;
    }
    ~this() nothrow @nogc { destroyed[id]++; }
}

// A key whose hashing raises an Error for id 2, after the key is built.
struct HashKey
{
    int id;
    size_t toHash() const nothrow @safe
    {
        if (id == 2)
            cast(void) boom(null, 0);
        return id;
    }
    bool opEquals(ref const HashKey o) const nothrow @safe { return id == o.id; }
    ~this() nothrow @nogc { destroyed[id]++; }
}

// A key whose hashing throws an Exception for id 2, after the key is built.
struct ThrowingHashKey
{
    int id;
    size_t toHash() const @safe
    {
        if (id == 2)
            throw new Exception("hash");
        return id;
    }
    bool opEquals(ref const ThrowingHashKey o) const nothrow @safe { return id == o.id; }
    ~this() nothrow @nogc { destroyed[id]++; }
}

// Runs dg in a frame of its own, so no pointer to its locals stays on the caller's stack.
pragma(inline, false) void runInOwnFrame(scope void delegate() dg)
{
    try dg(); catch (Throwable) {}
}

// Clears the destructor counts.
void reset() { destroyed[] = 0; }

void main()
{
    GC.disable();

    // The second value raises after the first pair is in the table: nothing is destroyed at the
    // raise.
    reset();
    runInOwnFrame({ auto aa = ["a": Res(1), "b": Res(2)]; });
    assert(destroyed[1] == 0, "value raises: inserted pair destroyed at the raise");

    // The same with an Exception.
    reset();
    runInOwnFrame({ auto aa = ["a": ThrowingRes(1), "b": ThrowingRes(2)]; });
    assert(destroyed[1] == 0, "value throws: inserted pair destroyed at the raise");

    // The second key's hashing raises: that key is destroyed once at the raise with the flag, and
    // the first pair stays in the table.
    reset();
    runInOwnFrame({ auto aa = [HashKey(1): 10, HashKey(2): 20]; });
    assert(destroyed[2] == keyInFlight, "key raises: key in flight");
    assert(destroyed[1] == 0, "key raises: inserted pair destroyed at the raise");

    // The same with an Exception.
    reset();
    runInOwnFrame({ auto aa = [ThrowingHashKey(1): 10, ThrowingHashKey(2): 20]; });
    assert(destroyed[2] == keyInFlight, "key throws: key in flight");
    assert(destroyed[1] == 0, "key throws: inserted pair destroyed at the raise");

    // Without a raise, no part is destroyed before the literal is complete.
    reset();
    {
        auto aa = ["a": Res(1), "b": Res(3)];
        assert(destroyed[1] == 0 && destroyed[3] == 0, "no raise: part destroyed early");
    }
}
