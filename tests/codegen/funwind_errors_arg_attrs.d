// Under -funwind-errors, passing a by-value argument with a destructor before another argument
// keeps the caller's @safe, pure, @nogc and nothrow checks and inferred attributes as without the flag.

// RUN: %ldc -c %s
// RUN: %ldc -c -funwind-errors %s

struct SystemDtor
{
    int x;
    ~this() @system {}
}

struct ImpureGcDtor
{
    int x;
    ~this() {}
}

void takeSystem(SystemDtor s, int x) @trusted;
void takeImpureGc(ImpureGcDtor s, int x) pure @nogc @trusted;

// Passes an argument whose destructor is @system from @safe code.
void passFromSafe() @safe
{
    takeSystem(SystemDtor(1), 2);
}

// Passes an argument whose destructor is impure and may allocate from pure @nogc code.
void passFromPureNogc() pure @nogc
{
    takeImpureGc(ImpureGcDtor(1), 2);
}

// Infers its attributes from the same call as passFromSafe.
void inferred()()
{
    takeSystem(SystemDtor(1), 2);
}

static assert(is(typeof(&inferred!()) == void function() @safe));

// Infers its attributes from the same call as passFromPureNogc.
void inferredPureNogc()()
{
    takeImpureGc(ImpureGcDtor(1), 2);
}

static assert(is(typeof(&inferredPureNogc!()) == void function() pure @nogc @safe));

struct ThrowingDtor
{
    int x;
    ~this() {}
}

void takeThrowing(ThrowingDtor s, int x) nothrow;

// Passes an argument whose destructor may throw to a nothrow callee from nothrow code.
void passFromNothrow() nothrow
{
    takeThrowing(ThrowingDtor(1), 2);
}

// Infers its attributes from the same call as passFromNothrow.
void inferredNothrow()()
{
    takeThrowing(ThrowingDtor(1), 2);
}

static assert(is(typeof(&inferredNothrow!()) == void function() nothrow @system));
