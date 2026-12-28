// With -funwind-errors, an Error partway through building an aggregate destroys exactly the parts
// already built: a postblit's copied fields (incl. a static-array field), a struct's or class's
// fields in nothrow, inferred and throwing constructors (incl. an early return), the elements of a
// static-array copy (_d_arrayctor, _d_arraysetctor, copyEmplace), and the fields and elements of
// struct and array literals, also nested or passed as an argument, and the fields copied before a
// struct's own postblit raises. Each part is destroyed at most once. Union members and fields with
// a disabled destructor are left alone, and parts in GC memory are destroyed once even after a
// collection. An Exception keeps its existing cleanup, run once; where there is none without the
// flag, the flag adds it.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

import core.lifetime : copyEmplace;
import core.memory : GC;

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// Destructor calls on built parts (id != 0) and on .init parts (id == 0).
__gshared int destroyed, destroyedInit;
__gshared int[] failAt;

// The number of CountedPart postblit calls since the last reset, and the call that raises, or 0
// for none.
__gshared int copies, failAtCopy;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// A part whose postblit raises an Error when its id is in failAt.
struct Part
{
    int id;
    this(this) nothrow { foreach (f; failAt) if (f == id) cast(void) boom(null, 0); }
    ~this() nothrow @nogc { if (id != 0) destroyed++; else destroyedInit++; }
}

// A part whose postblit throws an Exception when its id is in failAt.
struct ThrowingPart
{
    int id;
    this(this) { foreach (f; failAt) if (f == id) throw new Exception("copy"); }
    ~this() nothrow @nogc { if (id != 0) destroyed++; else destroyedInit++; }
}

// A part whose postblit raises an Error on the failAtCopy-th copy.
struct CountedPart
{
    int id;
    this(this) nothrow { if (++copies == failAtCopy) cast(void) boom(null, 0); }
    ~this() nothrow @nogc { if (id != 0) destroyed++; else destroyedInit++; }
}

// Three fields whose third postblit may raise.
struct Triple { Part a, b, c; }

// A static-array field followed by a field whose postblit may raise.
struct WithArrayField { Part[2] arr; Part last; }

// A struct whose explicitly nothrow constructor raises after a field is set.
struct NothrowCtor
{
    Part p;
    this(int[] a) nothrow { p.id = 1; cast(void) boom(a, 5); }
}

// A struct whose inferred-attribute constructor raises after a field is set.
struct InferredCtor(T)
{
    Part p;
    T value;
    this(int[] a) { p.id = 1; cast(void) boom(a, 5); }
}

// A struct whose constructor may throw an Exception or raise an Error after a field is set.
struct ThrowingCtor
{
    Part p;
    this(int[] a, bool exception)
    {
        p.id = 1;
        if (exception)
            throw new Exception("ctor");
        cast(void) boom(a, 5);
    }
}

// A struct whose constructor returns early when asked, before raising otherwise.
struct EarlyReturnCtor
{
    Part p;
    this(int[] a, bool early) nothrow
    {
        p.id = 1;
        if (early)
            return;
        cast(void) boom(a, 5);
    }
}

// A class with a field that has a destructor, whose constructor raises.
class ClassWithField
{
    Part p;
    this(int[] a) nothrow { p.id = 1; cast(void) boom(a, 5); }
}

// Returns its argument, and throws an Exception when asked to.
int mayThrow(bool doThrow, int x) { if (doThrow) throw new Exception("thrown"); return x; }

// A literal with two parts that have destructors, then a plain field.
struct Literal { Part a; Part b; int x; }

// A literal holding a nested literal before a plain field.
struct Outer { Literal inner; int x; }

// Takes a literal by value.
void takeLiteral(Literal l) nothrow {}

// A struct whose own postblit raises an Error after its field was copied.
struct OwnPostblitRaises
{
    Part p;
    this(this) nothrow { cast(void) boom(null, 0); }
}

// A part whose destructor is disabled, so nothing may call it.
struct Undestroyable
{
    int id;
    @disable ~this();
}

// Holds an Undestroyable before a field whose initializer may raise.
struct HoldsUndestroyable
{
    Undestroyable u;
    int x;
}

// A nothrow constructor of a struct whose field's destructor is disabled.
struct UndestroyableField
{
    Undestroyable u;
    this(int[] a) nothrow { cast(void) boom(a, 0); }
}

// A struct with a Part in an anonymous union, which its destructor never destroys.
struct WithUnion
{
    union { Part p; long l; }
    int x;
}

// A class whose constructor raises after its field is set, allocated in GC memory.
class GcCtorRaises
{
    Part p;
    this(int[] a) nothrow { p.id = 9; cast(void) boom(a, 5); }
}

// Runs `dg` in its own stack frame, so nothing it allocated stays reachable from the caller's
// frame, and catches the Error it raises.
pragma(inline, false) void runInOwnFrame(scope void delegate() dg)
{
    try dg(); catch (Error) {}
}

// Resets the counters before a case.
void reset(int[] fail...)
{
    destroyed = 0;
    destroyedInit = 0;
    failAt = fail.dup;
    copies = 0;
    failAtCopy = 0;
}

// Checks that exactly `built` built parts and no .init part were destroyed since the last reset,
// so a part destroyed twice, the second time after it was reset, fails the check.
void assertDestroyed(int built, string what)
{
    assert(destroyed == built, what);
    assert(destroyedInit == 0, what ~ ": .init parts");
}

void main()
{
    int[3] arr;
    int[] a = arr[];

    // Postblit: the third field raises, so the first two copies are destroyed.
    Triple t = Triple(Part(1), Part(2), Part(3));
    reset(3);
    try { Triple copy = t; } catch (Error) {}
    assertDestroyed(2 * expected, "postblit");

    WithArrayField w = WithArrayField([Part(1), Part(2)], Part(3));
    reset(3);
    try { WithArrayField copy = w; } catch (Error) {}
    assertDestroyed(2 * expected, "postblit array field");

    reset();
    { Triple copy = t; }
    assertDestroyed(3, "postblit without an Error");

    // Constructors.
    reset();
    try { auto s = NothrowCtor(a); } catch (Error) {}
    assertDestroyed(expected, "nothrow constructor");
    reset();
    try { auto s = InferredCtor!int(a); } catch (Error) {}
    assertDestroyed(expected, "inferred constructor");
    reset();
    try { auto s = ThrowingCtor(a, false); } catch (Error) {}
    assertDestroyed(expected, "throwing constructor, Error");
    reset();
    try { auto s = ThrowingCtor(a, true); } catch (Exception) {}
    assertDestroyed(1, "throwing constructor, Exception");
    reset();
    { auto s = EarlyReturnCtor(a, true); }
    assertDestroyed(1, "early return");
    reset();
    try { auto c = new ClassWithField(a); } catch (Error) {}
    assertDestroyed(expected, "class constructor");

    // Static-array copies: the third element raises, so two are destroyed.
    Part[4] src = [Part(1), Part(2), Part(3), Part(4)];
    reset(3);
    try { Part[4] dst = src; } catch (Error) {}
    assertDestroyed(2 * expected, "_d_arrayctor");

    Part one = Part(5);
    reset(5);
    try { Part[3] dst = one; } catch (Error) {}
    assertDestroyed(0, "_d_arraysetctor, first copy raises");

    // The third copy raises, so the two copies before it are destroyed.
    CountedPart counted = CountedPart(6);
    reset();
    failAtCopy = 3;
    try { CountedPart[3] dst = counted; } catch (Error) {}
    assertDestroyed(2 * expected, "_d_arraysetctor, third copy raises");

    reset(3);
    Part[4] target = void;
    try copyEmplace(src, target); catch (Error) {}
    assertDestroyed(2 * expected, "copyEmplace");

    // Literals: the parts built before the raising element are destroyed.
    reset();
    try { auto l = Literal(Part(1), Part(2), boom(a, 5)); } catch (Error) {}
    assertDestroyed(2 * expected, "struct literal, Error");
    reset();
    try { auto l = Literal(Part(1), Part(2), mayThrow(true, 0)); } catch (Exception) {}
    assertDestroyed(2 * expected, "struct literal, Exception");
    reset();
    try { Part[3] x = [Part(1), Part(2), Part(boom(a, 5))]; } catch (Error) {}
    assertDestroyed(2 * expected, "array literal");
    reset();
    try { auto o = Outer(Literal(Part(1), Part(2), 0), boom(a, 5)); } catch (Error) {}
    assertDestroyed(2 * expected, "nested literal");
    reset();
    try takeLiteral(Literal(Part(1), Part(2), boom(a, 5))); catch (Error) {}
    assertDestroyed(2 * expected, "literal argument");
    reset();
    { auto l = Literal(Part(1), Part(2), boom(a, 0)); }
    assertDestroyed(2, "struct literal without an Error");

    // A struct's own postblit raises: the copied field is destroyed.
    OwnPostblitRaises own = OwnPostblitRaises(Part(1));
    reset();
    try { OwnPostblitRaises copy = own; } catch (Error) {}
    assertDestroyed(expected, "own postblit");

    // A disabled destructor is never called; these compile and link with the flag.
    try { auto h = new HoldsUndestroyable(Undestroyable(1), boom(a, 5)); } catch (Error) {}
    { auto u = new UndestroyableField(a); }

    // An anonymous-union member is not destroyed.
    reset();
    try { auto withUnion = WithUnion(p: Part(1), x: boom(a, 5)); } catch (Error) {}
    assertDestroyed(0, "union member");

    // Parts in GC memory are destroyed once: the GC finalizing their memory later sees them reset.
    // The first collection finalizes the garbage of the earlier cases, so the counts after the
    // second one come from the memory allocated here.
    GC.collect();
    reset();
    runInOwnFrame({ auto arrayInGc = [Part(1), Part(2), Part(boom(a, 5))]; });
    runInOwnFrame({ auto objectInGc = new GcCtorRaises(a); });
    runInOwnFrame({ auto structInGc = new Literal(Part(1), Part(2), boom(a, 5)); });
    assertDestroyed(5 * expected, "GC memory, unwinding");
    reset();
    GC.collect();
    // A finalized .init part shows that the collection freed memory allocated here.
    version (UnwindErrors)
    {
        assert(destroyedInit > 0, "GC memory, finalization ran");
        assert(destroyed == 0, "GC memory, finalization");
    }

    ThrowingPart[3] tsrc = [ThrowingPart(1), ThrowingPart(2), ThrowingPart(3)];
    reset(3);
    try { ThrowingPart[3] dst = tsrc; } catch (Exception) {}
    assertDestroyed(2, "array copy, Exception");
}
