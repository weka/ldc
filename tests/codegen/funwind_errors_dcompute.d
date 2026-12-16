// `@compute` device code runs a local destructor on fallthrough and early return and has no
// invoke or landing pad, with or without -funwind-errors. Postblit, constructor and local cleanups
// and compile-time evaluation in a `@compute` module compile in both modes.

// REQUIRES: target_NVPTX
// The device module is written to a file, so LLVM verifies it.
// RUN: %ldc -c -mdcompute-targets=cuda-350 -m64 -mdcompute-file-prefix=%t.off -output-ll -output-o %s && FileCheck %s < %t.off_cuda350_64.ll && FileCheck %s --check-prefix=NOEH < %t.off_cuda350_64.ll
// RUN: %ldc -c -funwind-errors -mdcompute-targets=cuda-350 -m64 -mdcompute-file-prefix=%t.on -output-ll -output-o %s && FileCheck %s < %t.on_cuda350_64.ll && FileCheck %s --check-prefix=NOEH < %t.on_cuda350_64.ll

// NOEH-NOT: invoke
// NOEH-NOT: landingpad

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

// A user postblit over a field with a destructor, which -funwind-errors leaves alone in @compute code.
struct WithUserPostblit
{
    WithPostblitAndDtor field;
    this(this) nothrow @nogc {}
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

// A device function whose local destructor runs when it falls through its end.
// CHECK-LABEL: define{{.*}}fallsThroughWithDtor
// CHECK: call{{.*}}__dtor
// CHECK: ret void
void fallsThroughWithDtor(int* count) nothrow @nogc
{
    WithPostblitAndDtor local;
    *count += 1;
}

// A device function whose local destructor runs on its early return and on fallthrough.
// CHECK-LABEL: define{{.*}}returnsEarlyWithDtor
// CHECK: {{^}}finally:{{.*}}preds = %endif, %if
// CHECK-NEXT: call{{.*}}__dtor
void returnsEarlyWithDtor(int* count) nothrow @nogc
{
    WithPostblitAndDtor local;
    if (*count > 0)
        return;
    *count += 1;
}

enum evaluated = localWithDtor();

@kernel void kernel(GlobalPointer!int p)
{
    auto w = WithFieldDtor(evaluated);
    WithUserPostblit original;
    auto copy = original;
    int count;
    fallsThroughWithDtor(&count);
    returnsEarlyWithDtor(&count);
    *p = w.field.x + localWithDtor() + count;
}
