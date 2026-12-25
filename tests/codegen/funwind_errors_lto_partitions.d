// A program built with -funwind-errors and full LTO split into several partitions by lld doesn't
// link against a druntime built without the flag, since the reference to the druntime marker
// survives the partitioning.

// REQUIRES: LTO, Linux, ld_lld

// The default druntime is built without the flag; the run that links compiles the marker in.
// RUN: not %ldc -funwind-errors -flto=full -linker=lld -L--lto-partitions=4 -of=%t%exe %s 2>&1 | FileCheck %s
// RUN: %ldc -funwind-errors -flto=full -linker=lld -L--lto-partitions=4 -of=%t.ok%exe %s %runtimedir/src/rt/unwind_errors.d

// CHECK: undefined symbol: _d_unwind_errors_druntime

void main() {}
