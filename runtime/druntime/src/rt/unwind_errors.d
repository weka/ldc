// Runtime support for code built with -funwind-errors: destroys the values that an unwind guard
// covers, and defines the marker that such code references.
//
// License: Distributed under the Boost Software License 1.0
// (http://www.boost.org/LICENSE_1_0.txt).
module rt.unwind_errors;

pragma(LDC_no_moduleinfo); // not needed; without -funwind-errors the module is empty

version (LDC_UnwindErrors):

// Defined only in a druntime built with -funwind-errors. Every module built with the flag references
// it, so linking such a module against a druntime built without the flag fails.
extern (C) __gshared ubyte _d_unwind_errors_druntime;

// Destroys `count` values of `size` bytes at `p`, the last first, with `dtor`, and copies the
// `size` bytes at `init + i * initStride` (or zeros, when `init` is null) over value i, so a later
// finalization of GC memory holding it is harmless. When a destructor raises, the values before it
// are still destroyed. Does nothing for a null `p`.
extern (C) void _d_unwind_destroy(void* p, size_t count, size_t size, void function(void*) dtor,
                                  const(void)* init, size_t initStride)
{
    if (p is null)
        return;

    // The number of values not destroyed yet.
    size_t remaining = count;
    scope (exit)
    {
        if (remaining > 0)
            _d_unwind_destroy(p, remaining, size, dtor, init, initStride);
    }
    while (remaining > 0)
    {
        --remaining;
        // The value destroyed in this iteration.
        void* value = p + remaining * size;
        scope (exit) resetToInit(value, size, init is null ? null : init + remaining * initStride);
        dtor(value);
    }
}

// Copies `init`, or zeros when it is null, over the `size` bytes at `value`.
private void resetToInit(void* value, size_t size, const(void)* init) nothrow @nogc
{
    import core.stdc.string : memcpy, memset;

    if (init is null)
        memset(value, 0, size);
    else
        memcpy(value, init, size);
}
