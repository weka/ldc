// A module built with -funwind-errors references a marker that only a druntime built with the flag
// defines, and also the Phobos marker when it imports Phobos, so linking it against a runtime built
// without the flag fails. Without the flag, or under -betterC, nothing references a marker.

// RUN: %ldc -funwind-errors -c -output-ll -of=%t.on.ll %s && FileCheck %s --check-prefix=ON < %t.on.ll
// RUN: %ldc -funwind-errors -d-version=ImportPhobos -c -output-ll -of=%t.phobos.ll %s && FileCheck %s --check-prefix=PHOBOS < %t.phobos.ll
// RUN: %ldc -funwind-errors -d-version=ImportPhobosEtc -c -output-ll -of=%t.phobosetc.ll %s && FileCheck %s --check-prefix=PHOBOS < %t.phobosetc.ll
// RUN: %ldc -funwind-errors -d-version=ImportDruntimeEtc -c -output-ll -of=%t.druntimeetc.ll %s && FileCheck %s --check-prefix=ON < %t.druntimeetc.ll
// RUN: %ldc -c -output-ll -of=%t.off.ll %s && FileCheck %s --check-prefix=OFF < %t.off.ll
// RUN: %ldc -betterC -funwind-errors -c -output-ll -of=%t.betterc.ll %s && FileCheck %s --check-prefix=OFF < %t.betterc.ll

// The default druntime of the test suite is built without the flag.
// RUN: not %ldc -funwind-errors -of=%t%exe %s 2>&1 | FileCheck %s --check-prefix=LINK

// ON: @llvm.used = {{.*}}_d_unwind_errors_druntime
// ON-NOT: _d_unwind_errors_phobos

// PHOBOS: @llvm.used = {{.*}}_d_unwind_errors_druntime{{.*}}_d_unwind_errors_phobos

// OFF-NOT: _d_unwind_errors

// LINK: _d_unwind_errors_druntime

version (ImportPhobos)
    import std.typecons : Flag;

// Phobos ships the `etc.c` package.
version (ImportPhobosEtc)
    import etc.c.zlib : z_stream;

// Druntime ships the rest of the `etc` package.
version (ImportDruntimeEtc)
{
    import etc.linux.memoryerror;
    import etc.valgrind.valgrind;
}

extern (C) int main() { return 0; }
