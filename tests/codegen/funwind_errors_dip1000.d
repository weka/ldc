// Under -funwind-errors, passing a by-value argument with a destructor before a slice of a local
// keeps the caller's -preview=dip1000 scope checks as without the flag, also in a typeof in a
// struct body.

// RUN: %ldc -c -o- -preview=dip1000 %s
// RUN: %ldc -c -o- -preview=dip1000 -funwind-errors %s
// RUN: not %ldc -c -o- -preview=dip1000 -d-version=Escape %s 2>&1 | FileCheck %s
// RUN: not %ldc -c -o- -preview=dip1000 -funwind-errors -d-version=Escape %s 2>&1 | FileCheck %s

struct WithDtor
{
    int x;
    ~this() @safe {}
}

void takeScope(WithDtor s, scope int[] a) @safe;
void takeEscaping(WithDtor s, int[] a) @safe;

// Passes a slice of a local to a scope parameter after an argument with a destructor.
void passToScope() @safe
{
    int[3] buffer;
    takeScope(WithDtor(1), buffer[]);
}

// Names the type of a call passing a field with a destructor before a scope argument.
struct TypeofInStruct
{
    WithDtor field;
    alias Result = typeof(takeScopeResult(field, null));
    Result result;
}

int takeScopeResult(WithDtor s, scope int[] a) @safe;

version (Escape)
{
    // Passes a slice of a local to a parameter that may escape it, after an argument with a destructor.
    void passToEscaping() @safe
    {
        int[3] buffer;
        // CHECK: Error: reference to local variable `buffer` assigned to non-scope parameter `a` calling `takeEscaping`
        takeEscaping(WithDtor(1), buffer[]);
    }
}
