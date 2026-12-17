// -funwind-errors is a compile error for a 32-bit x86 target.

// REQUIRES: target_X86

// RUN: not %ldc -c -o- -mtriple=i686-linux-gnu -funwind-errors %s 2>&1 | FileCheck %s

// CHECK: Error: `-funwind-errors` is not supported for 32-bit x86 targets

// Compiles fine on its own.
void f() {}
