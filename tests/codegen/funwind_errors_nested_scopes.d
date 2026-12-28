// Under -funwind-errors, a call with a by-value argument that has a destructor compiles as without
// the flag in an aggregate, template or default argument, also one nested in a function.

// RUN: %ldc -c -o- %s
// RUN: %ldc -c -o- -funwind-errors %s

struct WithDtor
{
    int x;
    ~this() @safe nothrow {}
}

int take(WithDtor w, int a) @safe nothrow { return a + 1; }
int one() @safe nothrow { return 1; }

// A module-level struct whose field initializer calls take.
struct ModuleLevel
{
    int field = take(WithDtor(1), one());
}

// A module-level default argument that calls take.
int withDefault(int a = take(WithDtor(1), one())) @safe nothrow { return a; }

// Aggregates and templates nested in a function body, each evaluating take at compile time.
void nested() @safe
{
    struct LocalStruct
    {
        int field = take(WithDtor(1), one());
    }

    static struct LocalStaticStruct
    {
        enum value = take(WithDtor(1), one());
    }

    class LocalClass
    {
        int field = take(WithDtor(1), one());
    }

    union LocalUnion
    {
        int field = take(WithDtor(1), one());
    }

    template LocalTemplate()
    {
        enum value = take(WithDtor(1), one());
    }

    LocalStruct s;
    int[LocalStaticStruct.value] arr;
    enum fromTemplate = LocalTemplate!().value;
    cast(void) withDefault();
}
