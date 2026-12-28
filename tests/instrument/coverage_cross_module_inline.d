// With -cov, a pragma(inline, true) function from another module is called,
// not inlined: an inlined copy runs without coverage counters, so the
// function's own line would read 0 although it ran.

// REQUIRES: Linux

// RUN: %ldc -cov -O0 -I%S -c -output-ll -of=%t.ll %s && FileCheck --check-prefix=IR %s < %t.ll

// RUN: mkdir -p %t-lst
// RUN: %ldc -cov -I%S -c -of=%t-input%obj %S/inputs/coverage_inline_input.d
// RUN: %ldc -cov -I%S -c -of=%t-main%obj %s
// RUN: %ldc -of=%t%exe %t-input%obj %t-main%obj
// RUN: %t%exe --DRT-covopt="dstpath:%t-lst"
// RUN: cat %t-lst/*coverage_inline_input.lst | FileCheck --check-prefix=LST %s

module coverage_cross_module_inline;

import inputs.coverage_inline_input;

// IR-LABEL: define{{.*}} @_Dmain(
int main()
{
    // IR: call {{.*}}twice
    return twice(2) == 4 ? 0 : 1;
}

// LST: 1|    return x * 2;
