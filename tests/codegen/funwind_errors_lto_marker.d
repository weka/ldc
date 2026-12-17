// A program built with -funwind-errors and LTO doesn't link against a druntime built without the
// flag, since the reference to the druntime marker survives full LTO and ThinLTO.

// REQUIRES: LTO

// The default druntime is built without the flag; the runs that link compile the marker in.
// RUN: not %ldc -funwind-errors -flto=full -of=%t.full%exe %s 2>&1 | FileCheck %s
// RUN: not %ldc -funwind-errors -flto=thin -of=%t.thin%exe %s 2>&1 | FileCheck %s
// RUN: %ldc -funwind-errors -flto=full -of=%t.fullok%exe %s %runtimedir/src/rt/unwind_errors.d
// RUN: %ldc -funwind-errors -flto=thin -of=%t.thinok%exe %s %runtimedir/src/rt/unwind_errors.d

// CHECK: _d_unwind_errors_druntime

void main() {}
