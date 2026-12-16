// Under -funwind-errors, a struct whose fields have @safe @nogc nothrow pure postblits and
// destructors keeps those attributes on its generated postblit, and the partial-copy cleanup of
// a generated postblit or of copyEmplace on a static array doesn't add a field destructor's
// weaker attributes.

// RUN: %ldc -c %s
// RUN: %ldc -c -funwind-errors %s

struct Field
{
    this(this) @safe @nogc nothrow pure {}
    ~this() @safe @nogc nothrow pure {}
}

struct Pair
{
    Field first;
    Field second;
}

// Copies a Pair, which calls its generated postblit.
Pair copy(ref Pair p) @safe @nogc nothrow pure
{
    Pair q = p;
    return q;
}

// A field with a nothrow @nogc postblit and an unattributed destructor.
struct LooseDtorField
{
    int x;
    this(this) nothrow @nogc {}
    ~this() {}
}

// Two such fields, so the generated postblit has partial-copy cleanup.
struct LoosePair
{
    LooseDtorField first;
    LooseDtorField second;
}

// Copies a LoosePair from nothrow @nogc code.
LoosePair copyLoosePair(ref LoosePair p) nothrow @nogc
{
    return p;
}

// An element with a nothrow copy constructor and an unattributed destructor.
struct LooseCopyElem
{
    int x;
    this(ref return scope LooseCopyElem o) nothrow { x = o.x; }
    ~this() {}
}

// Copies a static array of LooseCopyElem from nothrow code.
void copyLooseArray(ref LooseCopyElem[2] src, ref LooseCopyElem[2] dst) nothrow
{
    import core.lifetime : copyEmplace;
    copyEmplace(src, dst);
}
