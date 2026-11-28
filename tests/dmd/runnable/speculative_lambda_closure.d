// A template function literal first instantiated speculatively (in typeof / __traits(compiles)),
// then called for real through the same instance, must still capture the enclosing locals.

int typesThenCall(alias fn)() { alias T = typeof(fn(1)); return fn(1); }
int compilesThenCall(alias fn)() { static if (__traits(compiles, fn(1))) return fn(1); else return -1; }
void delegateAfterTypeof(alias fn)(ref int delegate(int) dg) { alias T = typeof(fn(1)); dg = (int y) => fn(y); }

int delegate(int) escaped;

int testTypesThenCall() {
    int a = 41;
    int r = typesThenCall!((x) => x + a)();
    a = 100;
    return r;
}

int testCompilesThenCall() {
    int a = 10;
    return compilesThenCall!((x) { a += x; return a; })() + a;
}

// The reused instance escapes as a delegate after a speculative instantiation, so the enclosing
// frame must be a heap closure holding `a`.
void makeEscaped() {
    int a = 5;
    delegateAfterTypeof!((x) => x + a)(escaped);
    a = 7;
}

void main() {
    assert(testTypesThenCall() == 42);
    assert(testCompilesThenCall() == 22);
    makeEscaped();
    assert(escaped(1) == 8);
}
