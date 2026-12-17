// An associative-array literal evaluates each key and then its value, pair by pair, in source
// order, with or without -funwind-errors, whether the key type has a destructor (the flag's
// pair-by-pair path) or not.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

// The ids of the evaluated keys and values, in order.
__gshared int[4] order;
__gshared size_t orderLength;

// Records the evaluation of `id` and returns it.
int note(int id) nothrow @nogc
{
    order[orderLength++] = id;
    return id;
}

// A key type with a destructor.
struct Key
{
    int id;
    ~this() nothrow @nogc {}
    size_t toHash() const nothrow @safe { return id; }
    bool opEquals(ref const(Key) other) const nothrow @safe { return id == other.id; }
}

// Clears the record before a case.
void reset() { order[] = 0; orderLength = 0; }

void main()
{
    reset();
    auto withDtor = [Key(note(1)): note(2), Key(note(3)): note(4)];
    assert(withDtor.length == 2);
    assert(order == [1, 2, 3, 4], "key with a destructor");

    reset();
    auto plain = [note(1): note(2), note(3): note(4)];
    assert(plain.length == 2);
    assert(order == [1, 2, 3, 4], "key without a destructor");
}
