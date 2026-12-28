// -funwind-errors leaves the inferred attributes of a template struct's constructor unchanged,
// whether its fields' destructors may throw or are @system and impure, and a @safe constructor of
// a struct with a @system field destructor still compiles. A constructor whose @safe, pure and
// @nogc are inferred keeps them and still destroys its fields, on the Error path, through a field
// destructor that is none of these, without the deprecation for a constructor stricter than its
// field destructors.

// RUN: %ldc -c -o- -de %s
// RUN: %ldc -funwind-errors -c -o- -de %s
// RUN: %ldc -funwind-errors -c -output-ll -of=%t.ll %s && FileCheck %s < %t.ll

struct ThrowingDtor
{
    ~this() {}
}

struct SystemDtor
{
    ~this() nothrow @system { impureCounter++; }
}

__gshared int impureCounter;

struct WithThrowingField(T)
{
    ThrowingDtor field;
    T value;
    this(int) {}
}

struct WithSystemField(T)
{
    SystemDtor field;
    T value;
    this(int) {}
}

enum attributes(alias f) = [__traits(getFunctionAttributes, f)];

static assert(attributes!(WithThrowingField!int.__ctor) == ["nothrow", "ref", "@system"]);
static assert(attributes!(WithSystemField!int.__ctor) == ["nothrow", "ref", "@system"]);

struct SafeCtorSystemField
{
    SystemDtor field;
    this(int) @safe nothrow {}
}

struct WithGcSystemDtor
{
    int[] values;
    ~this() nothrow @system { values ~= 1; }
}

struct InferredCtor(T)
{
    WithGcSystemDtor field;
    T value;
    this(int) nothrow {}
}

static assert(attributes!(InferredCtor!int.__ctor) == ["pure", "nothrow", "@nogc", "ref", "@safe"]);

// Emits InferredCtor!int's constructor into this object file.
InferredCtor!int makeInferred() { return InferredCtor!int(1); }

// CHECK-LABEL: define{{.*}}InferredCtor{{.*}}6__ctor
// CHECK: _d_unwind_destroy
// CHECK: {{^}}}

// A nothrow constructor stricter than its field's destructor, which -de must accept.
struct StrictNothrowCtor
{
    WithGcSystemDtor field;
    int value;
    this(int v) nothrow @nogc pure @safe { value = v; }
}
