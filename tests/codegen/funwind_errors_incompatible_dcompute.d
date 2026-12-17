// -funwind-errors is a compile error together with dcompute, and the error names both options.

// REQUIRES: target_NVPTX
// RUN: not %ldc -c -o- -funwind-errors -mdcompute-targets=cuda-350 %s 2>&1 | FileCheck %s

// CHECK: Error: `-funwind-errors` cannot be combined with `-mdcompute-targets`

// Compiles fine on its own.
void f() {}
