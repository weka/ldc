// With -funwind-errors a user postblit or a copy constructor that raises, and a generated field
// postblit in which a later field's postblit raises, reset each field they destroy to the field's
// own initial value, also each element of a two-dimensional static-array field with per-element
// initializers. Without the flag the fields keep the values the copy left.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -O3 -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc { return a[i]; }

// The empty array that makes boom raise.
__gshared int[] empty;

// A field type with a non-zero initializer and a destructor.
struct Field
{
    int id = 7;
    ~this() nothrow @nogc {}
}

// A field type with a non-zero initializer, a destructor and a postblit that adds 100 to its id.
struct CopiedField
{
    int id = 7;
    this(this) nothrow @nogc { id += 100; }
    ~this() nothrow @nogc {}
}

// A field type whose postblit raises.
struct RaisingField
{
    this(this) nothrow @nogc { cast(void) boom(empty, 5); }
    ~this() nothrow @nogc {}
}

// A struct whose postblit adds 100 to every field and then raises.
struct UserPostblit
{
    int before = 5;
    Field initialized = Field(3);
    Field[2][2] grid = [[Field(1), Field(2)], [Field(4), Field(5)]];

    this(this) nothrow
    {
        initialized.id += 100;
        foreach (ref row; grid)
            foreach (ref field; row)
                field.id += 100;
        cast(void) boom(empty, 5);
    }
}

// A struct whose copy constructor copies every field, adds 100 to it and then raises.
struct CopyCtor
{
    int before = 5;
    Field initialized = Field(3);
    Field[2][2] grid = [[Field(1), Field(2)], [Field(4), Field(5)]];

    this(ref return scope const CopyCtor other) nothrow
    {
        initialized.id = other.initialized.id + 100;
        foreach (i, ref row; grid)
            foreach (j, ref field; row)
                field.id = other.grid[i][j].id + 100;
        cast(void) boom(empty, 5);
    }
}

// A struct whose generated field postblit copies its CopiedField fields and then raises in the
// postblit of the last field.
struct FieldPostblit
{
    int before = 5;
    CopiedField initialized = CopiedField(3);
    CopiedField[2][2] grid = [[CopiedField(1), CopiedField(2)], [CopiedField(4), CopiedField(5)]];
    RaisingField last;
}

// Sets the ids of `o`'s fields to values that differ from their initial ones.
void setFields(T)(ref T o) nothrow @nogc
{
    o.initialized.id = 20;
    o.grid[0][0].id = 21;
    o.grid[0][1].id = 22;
    o.grid[1][0].id = 23;
    o.grid[1][1].id = 24;
}

// Checks the fields of `o` after its copy raised: the initial values with the flag, the values
// setFields stored plus the 100 the copy added without it.
void checkFields(T)(ref T o)
{
    version (UnwindErrors)
    {
        assert(o.initialized.id == 3);
        assert(o.grid[0][0].id == 1);
        assert(o.grid[0][1].id == 2);
        assert(o.grid[1][0].id == 4);
        assert(o.grid[1][1].id == 5);
    }
    else
    {
        assert(o.initialized.id == 120);
        assert(o.grid[0][0].id == 121);
        assert(o.grid[0][1].id == 122);
        assert(o.grid[1][0].id == 123);
        assert(o.grid[1][1].id == 124);
    }
    assert(o.before == 5);
}

// Whether calling `copy` raised an Error.
bool raises(scope void delegate() copy)
{
    try
        copy();
    catch (Error)
        return true;
    return false;
}

// Runs the postblit of `T` on `dst` after copying the bytes of a source whose fields setFields
// changed.
void checkPostblit(T)(T* dst)
{
    import core.stdc.string : memcpy;

    // The source of the copy, whose bytes are copied without a postblit.
    T src = T.init;
    setFields(src);
    memcpy(dst, &src, T.sizeof);
    assert(raises({ dst.__xpostblit(); }));
    checkFields(*dst);
}

// Runs the copy constructor of CopyCtor on `dst` from a source whose fields setFields changed.
void checkCopyCtor(CopyCtor* dst)
{
    // The source of the copy.
    CopyCtor src;
    setFields(src);
    *dst = CopyCtor.init;
    assert(raises({ dst.__ctor(src); }));
    checkFields(*dst);
}

void main()
{
    // Stack memory for a UserPostblit copy.
    UserPostblit userPostblitOnStack = void;
    checkPostblit(new UserPostblit);
    checkPostblit(&userPostblitOnStack);

    // Stack memory for a FieldPostblit copy.
    FieldPostblit fieldPostblitOnStack = void;
    checkPostblit(new FieldPostblit);
    checkPostblit(&fieldPostblitOnStack);

    // Stack memory for a CopyCtor copy.
    CopyCtor copyCtorOnStack;
    checkCopyCtor(new CopyCtor);
    checkCopyCtor(&copyCtorOnStack);
}
