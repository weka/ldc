// -funwind-errors is a compile error together with -fno-exceptions, and the error names both
// options.

// RUN: not %ldc -c -o- -funwind-errors -fno-exceptions %s 2>&1 | FileCheck %s --check-prefix=NOEXC

// NOEXC: Error: `-funwind-errors` cannot be combined with `-fno-exceptions`

// Compiles fine on its own.
void f() {}
