// A nothrow function with a destructor calls its nothrow callees with `call` by default, and with
// `invoke` into a landing pad under -funwind-errors.

// RUN: %ldc -c -output-ll -of=%t.off.ll %s && FileCheck %s --check-prefix=OFF < %t.off.ll
// RUN: %ldc -c -funwind-errors -output-ll -of=%t.on.ll %s && FileCheck %s --check-prefix=ON < %t.on.ll

struct S
{
    ~this() nothrow @nogc {}
}

int callee(int i) nothrow @nogc;

// OFF-LABEL: define{{.*}}withDestructor
// OFF-NOT: invoke
// OFF: {{^}}}
// ON-LABEL: define{{.*}}withDestructor
// ON: invoke{{.*}}callee
// ON: {{landingpad|cleanuppad}}
int withDestructor(int i) nothrow @nogc
{
    S s;
    return callee(i);
}

// A function without a cleanup gets no landing pad under the flag either.
// OFF-LABEL: define{{.*}}withoutCleanup
// OFF-NOT: invoke
// OFF: {{^}}}
// ON-LABEL: define{{.*}}withoutCleanup
// ON-NOT: invoke
// ON-NOT: {{landingpad|cleanuppad}}
// ON: {{^}}}
int withoutCleanup(int i) nothrow @nogc
{
    return callee(i);
}

void takeWithDtor(S s, int i) nothrow @nogc;

// A call passing a by-value argument with a destructor before a later argument gets the argument
// cleanup only under the flag.
// OFF-LABEL: define{{.*}}passesDtorArgument
// OFF-NOT: unwindguard
// OFF: {{^}}}
// ON-LABEL: define{{.*}}passesDtorArgument
// ON: unwindguard
// ON: {{^}}}
void passesDtorArgument(int i) nothrow @nogc
{
    takeWithDtor(S(), callee(i));
}

void takeLast(int i, S s) nothrow @nogc;

// The last argument needs no cleanup, since nothing that can raise is evaluated after it.
// ON-LABEL: define{{.*}}passesDtorArgumentLast
// ON-NOT: unwindguard
// ON-NOT: invoke{{.*}}takeLast
// ON: {{^}}}
void passesDtorArgumentLast(ref S s, int i) nothrow @nogc
{
    takeLast(callee(i), s);
}
