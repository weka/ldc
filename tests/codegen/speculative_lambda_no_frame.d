// Tests that a template function literal instantiated only in a speculative context (typeof,
// __traits(compiles)) doesn't turn the locals it references into nested-frame (closure) variables,
// and isn't emitted; and that a later real call of the same instance still is.

// RUN: %ldc -c -output-ll -of=%t.ll %s && FileCheck %s < %t.ll

struct ArgTypes(Args...) { alias Types = Args; }
struct TypeSink { ArgTypes!Args opCall(Args...)(auto ref const Args args) const { return ArgTypes!Args.init; } }

// Only reads the types through the literal, never calls it.
size_t typesOnly(alias args)() { return typeof(args(TypeSink.init)).Types.length; }
bool compilesOnly(alias args)() { return __traits(compiles, args(TypeSink.init)); }

// First a speculative instantiation, then a real call reusing the same instance.
int typesThenCall(alias fn)() { alias T = typeof(fn(1)); return fn(1); }

// CHECK-NOT: %nest.viaTypeof =
// CHECK-NOT: %nest.viaCompiles =
// CHECK: %nest.viaReuse = type { i32 }

// CHECK-LABEL: define{{.*}} @{{.*}}viaTypeof
// CHECK-NOT: alloca %nest.
// CHECK: ret
size_t viaTypeof() {
    int a = 1;
    long b = 2;
    return typesOnly!((s) => s(a, b))();
}

// CHECK-LABEL: define{{.*}} @{{.*}}viaCompiles
// CHECK-NOT: alloca %nest.
// CHECK: ret
bool viaCompiles() {
    int a = 1;
    return compilesOnly!((s) => s(a))();
}

// CHECK-LABEL: define{{.*}} @{{.*}}viaReuse
// CHECK: alloca %nest.viaReuse
// CHECK: ret
int viaReuse() {
    int a = 41;
    return typesThenCall!((x) => x + a)();
}

// The literal instance used only in typeof is not emitted, the reused one is.
// CHECK-NOT: define{{.*}}viaTypeof{{.*}}__lambda
// CHECK: define{{.*}}viaReuse{{.*}}__lambda
