@deviceCode(CompileFor.deviceOnly) module funwind_errors_dcompute_renamed;

// -funwind-errors recognizes a `@compute` module attribute written through a renamed import of `compute`: the
// generated postblit, built before the module attribute is analyzed, gets no try/catch.

// REQUIRES: target_NVPTX
// RUN: %ldc -c -funwind-errors -mdcompute-targets=cuda-350 -m64 -mdcompute-file-prefix=funwind_renamed -o- %s

import ldc.dcompute : deviceCode = compute, CompileFor;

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

struct Pair
{
    WithPostblitAndDtor first;
    WithPostblit second;
}
