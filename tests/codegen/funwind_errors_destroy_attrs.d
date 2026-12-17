// The cleanups that -funwind-errors adds to druntime's copies keep the attributes that stock
// infers for them, even with an impure, @system destructor that throws, and an Exception that such
// a destructor throws while an Error unwinds is chained onto the Error.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors -I%runtimedir/src %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors -I%runtimedir/src %runtimedir/src/rt/unwind_errors.d -run %s

import core.exception : RangeError;
import core.internal.postblit : __ArrayPostblit;
import core.lifetime : copyEmplace;

// Destructor calls per id, for ids 1 to 3; id 0 is the initial value.
__gshared int[4] destroyed;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) pure nothrow @nogc @safe { return a[i]; }

// A value whose postblit raises an Error for id 2 and whose destructor is impure, @system and
// throws an Exception for id 1.
struct Loose
{
    int id;
    this(this) pure nothrow @nogc @safe
    {
        if (id == 2)
            cast(void) boom(null, 0);
    }
    ~this() @system
    {
        destroyed[id]++;
        if (id == 1)
            throw new Exception("destructor");
    }
}

// A value whose copy constructor raises an Error for id 2, with the same destructor as Loose.
struct LooseCopy
{
    int id;
    this(ref return scope LooseCopy other) pure nothrow @nogc @safe
    {
        if (other.id == 2)
            cast(void) boom(null, 0);
        id = other.id;
    }
    ~this() @system
    {
        destroyed[id]++;
        if (id == 1)
            throw new Exception("destructor");
    }
}

// A postblit of Loose elements has the attributes of the postblit alone, as in stock.
static assert([__traits(getFunctionAttributes, __ArrayPostblit!Loose)] ==
              ["pure", "nothrow", "@nogc", "@safe"]);

// Copies LooseCopy elements from nothrow code, which stock accepts since a nothrow copy never
// reaches the destructor call in copyEmplace's catch of an Exception.
void copyPair(ref LooseCopy[2] source, ref LooseCopy[2] target) nothrow
{
    copyEmplace(source, target);
}

// Returns whether `t` is a RangeError with an Exception from the destructor chained onto it.
bool isChainedError(Throwable t)
{
    return cast(RangeError) t !is null && t.next !is null && t.next.msg == "destructor" &&
           cast(Exception) t.next !is null;
}

void main()
{
    // Only the flag runs the cleanup, and only the flag unwinds safely through nothrow code.
    version (UnwindErrors)
    {
        Loose[3] values = [Loose(1), Loose(2), Loose(3)];
        Throwable postblitRaise;
        try __ArrayPostblit(values[]);
        catch (Throwable t) postblitRaise = t;
        assert(isChainedError(postblitRaise), "postblit raises");
        assert(destroyed == [0, 1, 0, 0], "postblit raises: copied element destroyed");
        assert(values[0].id == 0, "postblit raises: copied element reset");

        destroyed[] = 0;
        LooseCopy[2] source = [LooseCopy(1), LooseCopy(2)];
        LooseCopy[2] target = void;
        Throwable copyRaise;
        try copyPair(source, target);
        catch (Throwable t) copyRaise = t;
        assert(isChainedError(copyRaise), "copy raises");
        assert(target[0].id == 0, "copy raises: copied element reset");
        assert(destroyed == [0, 1, 0, 0], "copy raises: copied element destroyed");

        // Keeps the remaining values from throwing at the end of main.
        foreach (ref v; values)
            v.id = 0;
        foreach (ref v; source)
            v.id = 0;
        foreach (ref v; target)
            v.id = 0;
    }
}
