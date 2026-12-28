// With -funwind-errors, the cleanups of a nothrow function run when an Error unwinds through it in a
// program built with LTO, where the raising callee is in another module and inlined at link time;
// without the flag they are skipped.

// REQUIRES: LTO

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -O3 -funwind-errors -flto=full -c %S/inputs/funwind_errors_lto_callee.d -of=%t.callee.full%obj
// RUN: %ldc -O3 -funwind-errors -flto=full -I%S -of=%t.full%exe %s %t.callee.full%obj %runtimedir/src/rt/unwind_errors.d
// RUN: %t.full%exe
// RUN: %ldc -O3 -funwind-errors -flto=thin -c %S/inputs/funwind_errors_lto_callee.d -of=%t.callee.thin%obj
// RUN: %ldc -O3 -funwind-errors -flto=thin -I%S -of=%t.thin%exe %s %t.callee.thin%obj %runtimedir/src/rt/unwind_errors.d
// RUN: %t.thin%exe
// RUN: %ldc -funwind-errors -flto=full -c %S/inputs/funwind_errors_lto_callee.d -of=%t.callee.o0%obj
// RUN: %ldc -funwind-errors -flto=full -I%S -of=%t.o0%exe %s %t.callee.o0%obj %runtimedir/src/rt/unwind_errors.d
// RUN: %t.o0%exe
// RUN: %ldc -O3 -flto=full -c %S/inputs/funwind_errors_lto_callee.d -of=%t.callee.off%obj
// RUN: %ldc -O3 -flto=full -d-version=NoUnwindErrors -I%S -of=%t.off%exe %s %t.callee.off%obj
// RUN: %t.off%exe

import inputs.funwind_errors_lto_callee : boom;

version (NoUnwindErrors)
    enum expected = 0;
else
    enum expected = 1;

// Destructor calls on S values.
__gshared int dtors;

// Scope exits of callsBoom.
__gshared int scopeExits;

// A struct whose destructor counts its calls.
struct S
{
    ~this() nothrow @nogc { dtors++; }
}

// Calls a raising callee from another module with a destructor and a scope(exit) pending.
int callsBoom(int[] a) nothrow @nogc
{
    S s;
    scope (exit) scopeExits++;
    return boom(a, a.length);
}

void main()
{
    int[3] arr;
    try { cast(void) callsBoom(arr[]); } catch (Error) {}
    assert(dtors == expected);
    assert(scopeExits == expected);
}
