// With -cov, functions from another module are called, not inlined: an
// inlined copy runs without coverage counters, so the function's own lines
// would read 0 although they ran. This holds for pragma(inline, true), which
// overrides the inlining flags, and for ordinary cross-module inlining.

// REQUIRES: Linux

// RUN: %ldc -cov -O0 -I%S -c -output-ll -of=%t.O0.ll %s && FileCheck --check-prefix=COV %s < %t.O0.ll
// RUN: %ldc -cov -O3 -enable-cross-module-inlining -I%S -c -output-ll -of=%t.O3.ll %s && FileCheck --check-prefix=COV %s < %t.O3.ll
// RUN: %ldc -O3 -enable-cross-module-inlining -I%S -c -output-ll -of=%t.nocov.ll %s && FileCheck --check-prefix=NOCOV %s < %t.nocov.ll

// RUN: mkdir -p %t-lst
// RUN: %ldc -cov -I%S -c -of=%t-input%obj %S/inputs/coverage_inline_input.d
// RUN: %ldc -cov -I%S -c -of=%t-main%obj %s
// RUN: %ldc -of=%t%exe %t-input%obj %t-main%obj
// RUN: %t%exe --DRT-covopt="dstpath:%t-lst"
// RUN: cat %t-lst/*coverage_inline_input.lst | FileCheck --check-prefix=LST %s

module coverage_cross_module_inline;

import inputs.coverage_inline_input;

// COV-LABEL: define{{.*}} @_Dmain(
// COV-DAG: call {{.*}}5twice
// COV-DAG: call {{.*}}9plusThree
// NOCOV-LABEL: define{{.*}} @_Dmain(
// NOCOV-NOT: call
// NOCOV: ret
int main()
{
    return twice(2) + plusThree(1) == 8 ? 0 : 1;
}

// LST: {{^ +}}1|    return x * 2;
// LST: {{^ +}}1|    return x + 3;
