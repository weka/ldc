@(AliasSeq!(compute(CompileFor.deviceOnly))) module funwind_errors_dcompute_tuple;

// -funwind-errors recognizes a `@compute` module attribute written through a tuple: the
// generated postblit, built before the module attribute is analyzed, gets no try/catch.

// REQUIRES: target_NVPTX
// RUN: %ldc -c -funwind-errors -mdcompute-targets=cuda-350 -m64 -mdcompute-file-prefix=funwind_tuple -o- %s

import ldc.dcompute;
template AliasSeq(T...) { alias AliasSeq = T; }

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
