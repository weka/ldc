// -ctfe-coverage writes each line CTFE interpreted once: where an evaluation starts and the
// declaration of each function it interprets, as --ftime-trace's "CTFE start" and "CTFE func".

// RUN: %ldc -c -ctfe-coverage=%t.lines %s && FileCheck %s --implicit-check-not=ctfe-coverage.d < %t.lines
// Without the option nothing is written.
// RUN: rm -f %t.none && %ldc -c %s && not ls %t.none

module ctfecoverage;

// CHECK-DAG: ctfe-coverage.d:[[@LINE+1]]
int mulmul(int i)
{
    int mul = 666;
    for (; i > 0; i--)
        mul *= i;
    return mul;
}

// CHECK-DAG: ctfe-coverage.d:[[@LINE+1]]
int times(int mul, int i)
{
    return mul * i;
}

// CHECK-DAG: ctfe-coverage.d:[[@LINE+1]]
int muloddmul(int i)
{
    int mul = 666;
    for (; i > 0; i--)
        mul = times(mul, i);
    return mul;
}

// Never run at compile time, so not listed.
int runtimeOnly(int i)
{
    return i + 1;
}

struct Thing
{
    int m;
    // CHECK-DAG: ctfe-coverage.d:[[@LINE+1]]
    this(int i)
    {
        m = i % 2 ? muloddmul(i) : mulmul(i);
    }
}

// CHECK-DAG: ctfe-coverage.d:[[@LINE+1]]
static immutable Thing thing = Thing(123000);

// CHECK-DAG: ctfe-coverage.d:[[@LINE+1]]
int foo()
{
    auto thing2 = new Thing(123001);
    return 1;
}

// CHECK-DAG: ctfe-coverage.d:[[@LINE+1]]
enum f = foo();
