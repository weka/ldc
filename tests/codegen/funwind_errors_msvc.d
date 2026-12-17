// -funwind-errors is a compile error for a target with MSVC exception handling.

// REQUIRES: target_X86

// RUN: not %ldc -c -o- -mtriple=x86_64-pc-windows-msvc -funwind-errors %s 2>&1 | FileCheck %s

// CHECK: Error: `-funwind-errors` is not supported for targets with MSVC exception handling

// Compiles fine on its own.
void f() {}
