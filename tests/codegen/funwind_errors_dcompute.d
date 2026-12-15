// -funwind-errors leaves `@compute` modules unchanged: device code cannot hold the try/catch the flag
// adds, so postblit, constructor and local cleanups and compile-time evaluation compile as without it.

// REQUIRES: target_NVPTX
// RUN: %ldc -c -mdcompute-targets=cuda-350 -m64 -mdcompute-file-prefix=funwind_off -o- %s
// RUN: %ldc -c -funwind-errors -mdcompute-targets=cuda-350 -m64 -mdcompute-file-prefix=funwind_on -o- %s

@compute(CompileFor.deviceOnly) module funwind_errors_dcompute;

import ldc.dcompute;

struct WithPostblitAndDtor
{
    int x;
    this(this) nothrow @nogc {}
    ~this() nothrow @nogc {}
}

struct WithPostblit
{
    int x;
    this(this) nothrow @nogc {}
}

// Copying a Pair runs a generated postblit that destroys the first field if the second's postblit fails.
struct Pair
{
    WithPostblitAndDtor first;
    WithPostblit second;
}

struct WithFieldDtor
{
    WithPostblitAndDtor field;
    this(int x) nothrow @nogc { field.x = x; }
}

int localWithDtor() nothrow @nogc
{
    WithPostblitAndDtor local;
    return 1;
}

enum evaluated = localWithDtor();

@kernel void kernel(GlobalPointer!int p)
{
    auto w = WithFieldDtor(evaluated);
    *p = w.field.x + localWithDtor();
}
