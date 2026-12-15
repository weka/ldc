// Under -funwind-errors, an exception that compile-time evaluation leaves uncaught is reported with
// its own type and throw location, as without the flag, even when it passes through a function
// whose body the flag wraps.

// RUN: not %ldc -c -o- %s 2>&1 | FileCheck %s
// RUN: not %ldc -funwind-errors -c -o- %s 2>&1 | FileCheck %s

int withCleanup()
{
    int x;
    scope (exit) x++;
    // CHECK: funwind_errors_ctfe_uncaught.d([[@LINE+1]]): Error: uncaught CTFE exception `object.Exception("raised")`
    throw new Exception("raised");
}

// CHECK-NOT: thrown from here
enum value = withCleanup();
