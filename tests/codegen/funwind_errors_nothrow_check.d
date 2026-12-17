// A nothrow function that calls a function which may throw is a compile error, with and without
// -funwind-errors.

// RUN: not %ldc -c -o- %s 2>&1 | FileCheck %s
// RUN: not %ldc -funwind-errors -c -o- %s 2>&1 | FileCheck %s

void mayThrow() {}

// CHECK: funwind_errors_nothrow_check.d([[@LINE+2]]): Error: function `{{.*}}mayThrow` is not `nothrow`
// CHECK: funwind_errors_nothrow_check.d([[@LINE+1]]): Error: function `{{.*}}callsMayThrow` may throw but is marked as `nothrow`
void callsMayThrow() nothrow { mayThrow(); }
