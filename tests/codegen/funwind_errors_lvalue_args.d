// With -funwind-errors, passing a variable by value and then raising an Error in a later argument
// destroys the copy once and leaves the caller's variable alone. The struct has a destructor and no
// postblit or copy constructor, so the front end passes a bitwise copy with no temporary for it:
//
//     take(variable, raise());
//
// The copy must not be skipped, and the variable, which the copy's destruction would reset to its
// initial value, must not be destroyed in its place.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

version (UnwindErrors)
    enum expected = 1;
else
    enum expected = 0;

// The ids of the resources destroyed, in order.
__gshared int[8] destroyedIds;
__gshared size_t destroyedCount;

// A struct with a destructor and no postblit or copy constructor.
struct Resource
{
    int id = -1;
    this(int id) nothrow @nogc { this.id = id; }
    ~this() nothrow @nogc { destroyedIds[destroyedCount++ % $] = id; }
}

// A struct without a destructor and with the layout of Resource, which a cast reinterprets.
struct Plain
{
    int id;
}

// A Resource passed in memory.
struct Large
{
    Resource resource;
    int[40] pad;
}

// Raises a RangeError.
int raise() nothrow @nogc { int[] empty; return empty[0]; }

// Throws an Exception.
int throwException() { throw new Exception("thrown"); }

// Returns a Resource by value.
Resource make(int id) nothrow @nogc { return Resource(id); }

// Returns a static array by value.
Resource[2] makeArray() nothrow @nogc { return (Resource[2]).init; }

// Take a value, or a reference to one, and an int whose evaluation raises.
void take(Resource r, int x) nothrow @nogc {}
void takeLarge(Large l, int x) nothrow @nogc {}
void takeArray(Resource[2] a, int x) nothrow @nogc {}
void takeRef(ref Resource r, int x) nothrow @nogc {}

// Pass on the first element of a variadic parameter, taken by ref and by value.
void forwardRef(T...)(ref T args) { take(args[0], raise()); }
void forwardValue(T...)(T args) { take(args[0], raise()); }

// Construct the first element of a by-value variadic parameter in place, and check that it is kept.
void constructElement(T...)(T args)
{
    check("constructor call on a variadic parameter", expected, args[0].id,
        { take(args[0].__ctor(7), raise()); });
}

// A global tuple, whose elements no scope destroys.
alias Sequence(T...) = T;
__gshared Sequence!(Resource, int) globalTuple;

// Runs a call that raises, and checks that it destroyed `count` values with the id of `variable`
// and that `variable` kept its id.
void check(string what, int count, ref int variable, scope void delegate() call)
{
    const int id = variable;
    destroyedCount = 0;
    try call(); catch (Throwable) {}
    assert(destroyedCount == count, what);
    foreach (destroyedId; destroyedIds[0 .. count])
        assert(destroyedId == id, what);
    assert(variable == id, what);
}

void main()
{
    auto r = Resource(1);
    // Not const, so that the front end keeps the conditional.
    bool useVariable = true;

    check("variable", expected, r.id, { take(r, raise()); });
    // Stock already destroys the copy when the later argument throws an Exception.
    check("variable, Exception", 1, r.id, { take(r, throwException()); });

    check("variadic ref parameter", expected, r.id, { forwardRef(r); });
    // The copy of the element, and then the parameter itself.
    check("variadic by-value parameter", 2 * expected, r.id, { forwardValue(r); });

    globalTuple[0].id = 2;
    check("global tuple element", expected, globalTuple[0].id, { take(globalTuple[0], raise()); });

    check("conditional", expected, r.id, { take(useVariable ? r : make(3), raise()); });

    auto plain = Plain(4);
    check("cast", expected, plain.id, { take(cast(Resource) plain, raise()); });

    // The value of an explicit constructor call is the variable it builds.
    check("explicit constructor call", expected, r.id, { take(r.__ctor(1), raise()); });

    r.id = 7;
    constructElement(r);
    r.id = 1;

    Large large;
    large.resource.id = 5;
    check("struct in memory", expected, large.resource.id, { takeLarge(large, raise()); });

    Resource[2] array;
    array[0].id = array[1].id = 6;
    check("static array", 2 * expected, array[0].id, { takeArray(array, raise()); });
    check("element of a conditional", expected, array[0].id,
        { take((useVariable ? array : makeArray())[0], raise()); });

    // A ref argument is not copied, so nothing is destroyed.
    check("ref", 0, r.id, { takeRef(r, raise()); });
    // Without a raise the callee destroys the copy.
    check("no raise", 1, r.id, { take(r, 0); });
}
