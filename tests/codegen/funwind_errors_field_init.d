// With -funwind-errors a constructor that raises resets each field it destroys to the field's own
// initial value, also each element of a one- or two-dimensional static-array field with
// per-element initializers, and a `= void` field to zeros, for a D class, an extern(C++) class
// and a struct, in GC memory and on the stack. Without the flag the fields keep the values the
// constructor set.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -O3 -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// A field type with a non-zero initializer and a destructor.
struct Field
{
    int id = 7;
    ~this() nothrow @nogc {}
}

// A class whose constructor sets every field and then raises.
class C
{
    int before = 5;
    Field plain;
    Field initialized = Field(3);
    Field[2] array = [Field(1), Field(2)];
    Field[2][2] grid = [[Field(1), Field(2)], [Field(4), Field(5)]];
    Field uninitialized = void;

    this(int[] arr) nothrow
    {
        setFields(this);
        cast(void) boom(arr, 5);
    }
}

// An extern(C++) class, which has no monitor, whose constructor sets every field and then raises.
extern (C++) class CppC
{
    int before = 5;
    Field plain;
    Field initialized = Field(3);
    Field[2] array = [Field(1), Field(2)];
    Field[2][2] grid = [[Field(1), Field(2)], [Field(4), Field(5)]];
    Field uninitialized = void;

    // D linkage, so the constructor can take a D array.
    extern (D) this(int[] arr) nothrow
    {
        setFields(this);
        cast(void) boom(arr, 5);
    }
}

// A struct whose constructor sets every field and then raises.
struct S
{
    int before = 5;
    Field plain;
    Field initialized = Field(3);
    Field[2] array = [Field(1), Field(2)];
    Field[2][2] grid = [[Field(1), Field(2)], [Field(4), Field(5)]];
    Field uninitialized = void;

    this(int[] arr) nothrow
    {
        setFields(this);
        cast(void) boom(arr, 5);
    }
}

// Sets every Field of `o` to a value that differs from its initial one.
void setFields(T)(auto ref T o) nothrow @nogc
{
    o.plain.id = 10;
    o.initialized.id = 11;
    o.array[0].id = 12;
    o.array[1].id = 13;
    o.grid[0][0].id = 14;
    o.grid[0][1].id = 15;
    o.grid[1][0].id = 16;
    o.grid[1][1].id = 17;
    o.uninitialized.id = 18;
}

// Checks the Fields of `o` after its constructor raised: the initial values with the flag, the
// values setFields stored without it.
void checkFields(T)(ref T o)
{
    version (UnwindErrors)
    {
        assert(o.plain.id == 7);
        assert(o.initialized.id == 3);
        assert(o.array[0].id == 1);
        assert(o.array[1].id == 2);
        assert(o.grid[0][0].id == 1);
        assert(o.grid[0][1].id == 2);
        assert(o.grid[1][0].id == 4);
        assert(o.grid[1][1].id == 5);
        assert(o.uninitialized.id == 0);
    }
    else
    {
        assert(o.plain.id == 10);
        assert(o.initialized.id == 11);
        assert(o.array[0].id == 12);
        assert(o.array[1].id == 13);
        assert(o.grid[0][0].id == 14);
        assert(o.grid[0][1].id == 15);
        assert(o.grid[1][0].id == 16);
        assert(o.grid[1][1].id == 17);
        assert(o.uninitialized.id == 18);
    }
    assert(o.before == 5);
}

// Whether calling `ctor` raised an Error.
bool raises(scope void delegate() ctor)
{
    try
        ctor();
    catch (Error)
        return true;
    return false;
}

// Runs the constructor of a `T` object in `mem`, initialized from the class's init symbol.
void checkClass(T)(void[] mem)
{
    mem[] = __traits(initSymbol, T)[];
    T c = cast(T) mem.ptr;
    assert(raises({ c.__ctor(null); }));
    checkFields(c);
}

// Runs the constructor of a struct object at `s`, initialized to its init value.
void checkStruct(S* s)
{
    *s = S.init;
    assert(raises({ s.__ctor(null); }));
    checkFields(*s);
}

// Runs the constructor of a `T` object in GC memory and on the stack.
void checkClassMemory(T)()
{
    enum classSize = __traits(classInstanceSize, T);
    checkClass!T(new void[classSize]);
    // Pointer-aligned stack memory for a T object.
    size_t[(classSize + size_t.sizeof - 1) / size_t.sizeof] classOnStack = void;
    checkClass!T((cast(void*) classOnStack.ptr)[0 .. classSize]);
}

void main()
{
    checkClassMemory!C();
    checkClassMemory!CppC();

    checkStruct(new S);
    S structOnStack;
    checkStruct(&structOnStack);
}
