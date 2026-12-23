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
    // raises. Its attributes are those of the destructor. It does nothing during compile-time
    // evaluation.
    void unwindDestroy(T)(scope T[] values)
    {
        import core.internal.traits : BaseElemOf, hasElaborateDestructor, Unqual;

        // The struct type of each destroyed value.
        alias E = Unqual!(BaseElemOf!T);
        // A disabled destructor is never called.
        static if (is(E == struct) && hasElaborateDestructor!E && !__traits(isDisabled, E.__xdtor))
        {
            if (__ctfe)
                return;

            // The destroyed structs, the elements of nested static arrays flattened.
            E[] structs = () @trusted {
                return (cast(E*) values.ptr)[0 .. values.length * (T.sizeof / E.sizeof)];
            }();
            // The number of structs not destroyed yet.
            size_t remaining = structs.length;
            scope (exit)
            {
                if (remaining > 0)
                    unwindDestroy(structs[0 .. remaining]);
            }
            while (remaining > 0)
            {
                --remaining;
                // The index of the struct destroyed in this iteration.
                const size_t index = remaining;
                scope (exit) () @trusted {
                    import core.stdc.string : memcpy;
                    memcpy(&structs[index], __traits(initSymbol, E).ptr, E.sizeof);
                }();
                structs[index].__xdtor();
            }
        }
    }
}
