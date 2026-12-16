// A profile that cannot be written is reported with its file name.

// RUN: not %ldc -o- --ftime-trace --ftime-trace-file=%t.missing-dir/profile.json %s 2>&1 | FileCheck %s

// CHECK: Error writing --ftime-trace profile: could not open '{{.*}}.missing-dir/profile.json'

module ftimetracewriteerror;

void main() {}
