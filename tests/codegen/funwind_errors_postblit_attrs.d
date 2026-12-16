// Under -funwind-errors, a struct whose fields have @safe @nogc nothrow pure postblits and
// destructors keeps those attributes on its generated postblit.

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
