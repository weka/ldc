// Under -funwind-errors a constructor's field guard resets the field from the init symbol of the
// class or struct that holds it, at the field's offset, or from zeros when those bytes are all
// zeros, so the field type's own init symbol stays unreferenced.

// REQUIRES: target_X86

// RUN: %ldc -c -mtriple=x86_64-linux-gnu -funwind-errors -output-ll -of=%t.ll %s && FileCheck %s < %t.ll

// A field type with a non-zero initializer and a destructor.
struct Field
{
    int id = 7;
    ~this() nothrow @nogc {}
}

// A field type with a zero initializer and a destructor.
struct ZeroField
{
    int id;
    ~this() nothrow @nogc {}
}

int callee() nothrow @nogc;

// A class whose fields are reset from its init symbol, including a static-array field whose
// elements are reset from consecutive images.
// CHECK-LABEL: define{{.*}}1C6__ctorMFNbNiZC
// CHECK-NOT: 5Field6__initZ
// CHECK: _d_unwind_destroy({{.*}}, i64 2, i64 4, {{.*}}, {{ptr|i8\*}} getelementptr inbounds (i8, {{.*}}@{{.*}}1C6__initZ{{.*}}, i64 24), i64 4)
// CHECK-NOT: 5Field6__initZ
// CHECK: _d_unwind_destroy({{.*}}, i64 1, i64 4, {{.*}}, {{ptr|i8\*}} getelementptr inbounds (i8, {{.*}}@{{.*}}1C6__initZ{{.*}}, i64 20), i64 4)
// CHECK-NOT: 5Field6__initZ
// CHECK: {{^}}}
class C
{
    int before;
    Field field;
    Field[2] array = [Field(1), Field(2)];
    this() nothrow @nogc { before = callee(); }
}

// A struct whose field is reset from its init symbol, and whose zero-initialized field is reset
// from zeros.
// CHECK-LABEL: define{{.*}}5Outer6__ctorMFNbNcNiiZS
// CHECK-NOT: 5Field6__initZ
// CHECK: _d_unwind_destroy({{.*}}9ZeroField6__dtor{{.*}}, {{ptr|i8\*}} null, i64 4)
// CHECK-NOT: 5Field6__initZ
// CHECK: _d_unwind_destroy({{.*}}, {{ptr|i8\*}} getelementptr inbounds (i8, {{.*}}@{{.*}}5Outer6__initZ{{.*}}, i64 4), i64 4)
// CHECK-NOT: 5Field6__initZ
// CHECK: {{^}}}
struct Outer
{
    int x = 1;
    Field field;
    ZeroField zero;
    this(int) nothrow @nogc { x = callee(); }
}

// A struct whose initializer is all zeros resets its fields from zeros.
// CHECK-LABEL: define{{.*}}9ZeroOuter6__ctorMFNbNcNiiZS
// CHECK-NOT: __initZ
// CHECK: _d_unwind_destroy({{.*}}, {{ptr|i8\*}} null, i64 4)
// CHECK-NOT: __initZ
// CHECK: {{^}}}
struct ZeroOuter
{
    int x;
    ZeroField zero;
    this(int) nothrow @nogc { x = callee(); }
}
