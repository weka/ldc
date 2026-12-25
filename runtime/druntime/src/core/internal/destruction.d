/**
 This module contains implementations for destroying instances of types

  Copyright: Copyright Digital Mars 2000 - 2019.
  License: Distributed under the
       $(LINK2 http://www.boost.org/LICENSE_1_0.txt, Boost Software License 1.0).
     (See accompanying file LICENSE)
  Source: $(DRUNTIMESRC core/_internal/_destruction.d)
*/
module core.internal.destruction;

// compiler frontend lowers dynamic array deconstruction to this
void __ArrayDtor(T)(scope T[] a)
{   version (LDC_UnwindErrors) unwindArrayDtor(a); else
    foreach_reverse (ref T e; a)
        e.__xdtor();
}

public void destructRecurse(E, size_t n)(ref E[n] arr)
{
    import core.internal.traits : hasElaborateDestructor;

    static if (hasElaborateDestructor!E)
    {
        foreach_reverse (ref elem; arr)
            destructRecurse(elem);
    }
}

public void destructRecurse(S)(ref S s)
    if (is(S == struct))
{
    static if (__traits(hasMember, S, "__xdtor") &&
            // Bugzilla 14746: Check that it's the exact member of S.
            __traits(isSame, S, __traits(parent, s.__xdtor)))
        s.__xdtor();
}

// Test static struct
nothrow @safe @nogc unittest
{
    static int i = 0;
    static struct S { ~this() nothrow @safe @nogc { i = 42; } }
    S s;
    destructRecurse(s);
    assert(i == 42);
}

// -funwind-errors support. It is at the end of the module and is reached from statements appended to
// existing lines, so that without the flag no line of this module moves.
version (LDC_UnwindErrors)
{
    // Destroys the elements of `a`, the last first; when a destructor raises, the elements before it
    // are still destroyed.
    private void unwindArrayDtor(T)(scope T[] a)
    {
        // The number of elements not destroyed yet.
        size_t remaining = a.length;
        scope (exit)
        {
            if (remaining > 0)
                unwindDestroy(a[0 .. remaining]);
        }
        while (remaining > 0)
        {
            --remaining;
            a[remaining].__xdtor();
        }
    }

    // Destroys `values`, the last first, for the -funwind-errors cleanups of druntime templates:
    // resets each to its initial value, and still destroys the earlier ones when a destructor
    // raises. It is pure, nothrow and @nogc whatever the destructor, so a template that calls it
    // keeps its inferred attributes. It does nothing during compile-time evaluation.
    void unwindDestroy(T)(scope T[] values) @trusted pure nothrow @nogc
    {
        import core.internal.traits : BaseElemOf, hasElaborateDestructor, Unqual;

        // The struct type of each destroyed value.
        alias E = Unqual!(BaseElemOf!T);
        // A disabled destructor is never called.
        static if (is(E == struct) && hasElaborateDestructor!E && !__traits(isDisabled, E.__xdtor))
        {
            if (__ctfe)
                return;

            // Destroys the struct at `p`.
            static extern (C) void destroyOne(void* p)
            {
                (*cast(E*) p).__xdtor();
            }

            // `_d_unwind_destroy` with the attributes of this function. Stock reaches these
            // destructors only from a catch of an Exception or not at all, so the attributes it
            // infers leave theirs out; the cast keeps those attributes, so code that stock accepts
            // still compiles.
            alias Destroy = extern (C) void function(void*, size_t, size_t, void function(void*),
                                                     const(void)*, size_t) pure nothrow @nogc;
            (cast(Destroy) &_d_unwind_destroy)(cast(void*) values.ptr,
                values.length * (T.sizeof / E.sizeof), E.sizeof, &destroyOne,
                __traits(initSymbol, E).ptr, 0);
        }
    }

    // Defined in rt.unwind_errors.
    private extern (C) void _d_unwind_destroy(void* p, size_t count, size_t size,
                                              void function(void*) dtor, const(void)* init,
                                              size_t initStride);
}
