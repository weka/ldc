// With -funwind-errors, optimized builds keep the invoke and landing pad of a call to a nothrow
// function inside a cleanup scope, also after inlining, and the cleanups run at -O3.

// The flagged run compiles druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -O3 -funwind-errors -d-version=CheckIR -c -output-ll -of=%t.ll %s && FileCheck %s < %t.ll
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// Destructor calls on S values.
__gshared int dtors;

// A struct whose destructor counts its calls.
struct S
{
    ~this() nothrow @nogc { dtors++; }
}

// A nothrow function that LLVM inlines, and whose bounds check may raise an Error.
pragma(inline, true) int inlined(int[] a, size_t i) nothrow @nogc { return a[i]; }

version (CheckIR)
{
    // A nothrow function defined elsewhere, which may still raise an Error.
    int external(int i) nothrow @nogc;

    // CHECK-LABEL: define{{.*}}callsExternal
    // CHECK: invoke{{.*}}external
    // CHECK: landingpad
    // CHECK: {{^}}}
    int callsExternal(int i) nothrow @nogc
    {
        S s;
        return external(i);
    }
}

// CHECK-LABEL: define{{.*}}callsInlined
// CHECK: invoke{{.*}}_d_arraybounds
// CHECK: landingpad
// CHECK: {{^}}}
int callsInlined(int[] a, size_t i) nothrow @nogc
{
    S s;
    return inlined(a, i);
}

void main()
{
    int[3] arr;
    try { cast(void) callsInlined(arr[], 5); } catch (Error) {}
    assert(dtors == expected);
}
