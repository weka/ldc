// Under -betterC there are no exceptions, so -funwind-errors adds no landing pads.

// RUN: %ldc -betterC -funwind-errors -c -output-ll -of=%t.ll %s && FileCheck %s < %t.ll

struct S
{
    ~this() nothrow @nogc {}
}

int callee(int i) nothrow @nogc;

// CHECK-LABEL: define{{.*}}withDestructor
// CHECK-NOT: {{landingpad|cleanuppad}}
// CHECK: {{^}}}
extern (C) int withDestructor(int i) nothrow @nogc
{
    S s;
    scope (exit) callee(0);
    return callee(i);
}
