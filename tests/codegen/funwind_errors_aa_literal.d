// With -funwind-errors, a Throwable raised while an associative-array literal is built leaves a
// pair already in the table to the GC, never destroying it at the raise, and destroys a key whose
// hashing raises an Error or throws an Exception at the raise. A variable used as the key keeps its
// value. A literal built without a raise destroys nothing early.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

import core.memory : GC;

// The GC finalizes nothing at exit and, disabled in main, never collects, so the counts hold only
// the destructions at the raise: when the GC finalizes an abandoned table is not deterministic.
extern (C) __gshared string[] rt_options = ["gcopt=cleanup:none"];

version (UnwindErrors)
    enum keyInFlight = 1;
else
    enum keyInFlight = 0;

// Destructor calls per id, for ids 1 to 3; id 0 is the unbuilt state.
__gshared int[4] destroyed;

// Raises a RangeError when i is out of bounds.
int boom(int[] a, size_t i) nothrow @nogc @safe { return a[i]; }

// A value whose constructor raises an Error for id 2.
struct Res
{
    int id;
    this(int i) nothrow
    {
        if (i == 2)
            cast(void) boom(null, 0);
        id = i;
    }
    ~this() nothrow @nogc { destroyed[id]++; }
}

// A value whose constructor throws an Exception for id 2.
struct ThrowingRes
{
    int id;
    this(int i)
    {
        if (i == 2)
            throw new Exception("build");
        id = i;
    }
    ~this() nothrow @nogc { destroyed[id]++; }
}

// A key whose hashing raises an Error for id 2, after the key is built.
struct HashKey
{
    int id;
    size_t toHash() const nothrow @safe
    {
        if (id == 2)
            cast(void) boom(null, 0);
        return id;
    }
    bool opEquals(ref const HashKey o) const nothrow @safe { return id == o.id; }
    ~this() nothrow @nogc { destroyed[id]++; }
}

// An argument with a destructor, and the function that returns it.
struct Token { ~this() nothrow @nogc {} }
Token makeToken() nothrow @nogc { return Token(); }

// Returns its argument. The compiler has to assume that it may throw an Exception.
int mayThrow(int id) { if (id < 0) throw new Exception("id"); return id; }

// A key like HashKey, with constructors.
struct BuiltKey
{
    int id;
    this(int id) nothrow @nogc { this.id = id; }
    this(Token, int id) nothrow @nogc { this.id = id; }
    size_t toHash() const nothrow @safe
    {
        if (id == 2)
            cast(void) boom(null, 0);
        return id;
    }
    bool opEquals(ref const BuiltKey o) const nothrow @safe { return id == o.id; }
    ~this() nothrow @nogc { destroyed[id]++; }
}

// A struct that converts to its BuiltKey.
struct Wrapper
{
    BuiltKey key;
    alias key this;
    this(int id) nothrow @nogc { key.id = id; }
    this(Token, int id) nothrow @nogc { key.id = id; }
}

// A class that converts to its BuiltKey, and a struct that converts to an object of it.
class KeyHolder
{
    BuiltKey key;
    alias key this;
}
struct HolderReference
{
    KeyHolder holder;
    alias holder this;
    this(KeyHolder holder) nothrow @nogc { this.holder = holder; }
    ~this() nothrow @nogc {}
}

// A key whose hashing throws an Exception for id 2, after the key is built.
struct ThrowingHashKey
{
    int id;
    size_t toHash() const @safe
    {
        if (id == 2)
            throw new Exception("hash");
        return id;
    }
    bool opEquals(ref const ThrowingHashKey o) const nothrow @safe { return id == o.id; }
    ~this() nothrow @nogc { destroyed[id]++; }
}

// Returns a HashKey, and a static array of them, by value.
HashKey makeKey(int id) nothrow @nogc { return HashKey(id); }
HashKey[2] makeKeys() nothrow @nogc { return (HashKey[2]).init; }

// Uses the first element of a variadic parameter, taken by ref, as a key.
void insertRefKey(T...)(ref T args) { auto aa = [args[0]: 10]; }

// Runs dg in a frame of its own, so no pointer to its locals stays on the caller's stack.
pragma(inline, false) void runInOwnFrame(scope void delegate() dg)
{
    try dg(); catch (Throwable) {}
}

// Clears the destructor counts.
void reset() { destroyed[] = 0; }

void main()
{
    GC.disable();

    // The second value raises after the first pair is in the table: nothing is destroyed at the
    // raise.
    reset();
    runInOwnFrame({ auto aa = ["a": Res(1), "b": Res(2)]; });
    assert(destroyed[1] == 0, "value raises: inserted pair destroyed at the raise");

    // The same with an Exception.
    reset();
    runInOwnFrame({ auto aa = ["a": ThrowingRes(1), "b": ThrowingRes(2)]; });
    assert(destroyed[1] == 0, "value throws: inserted pair destroyed at the raise");

    // The second key's hashing raises: that key is destroyed once at the raise with the flag, and
    // the first pair stays in the table.
    reset();
    runInOwnFrame({ auto aa = [HashKey(1): 10, HashKey(2): 20]; });
    assert(destroyed[2] == keyInFlight, "key raises: key in flight");
    assert(destroyed[1] == 0, "key raises: inserted pair destroyed at the raise");

    // The same with an Exception.
    reset();
    runInOwnFrame({ auto aa = [ThrowingHashKey(1): 10, ThrowingHashKey(2): 20]; });
    assert(destroyed[2] == keyInFlight, "key throws: key in flight");
    assert(destroyed[1] == 0, "key throws: inserted pair destroyed at the raise");

    // The hashing of a key that is a variable raises: the literal has no copy of it yet, so nothing
    // is destroyed, and the variable keeps its value.
    auto variable = HashKey(2);
    reset();
    runInOwnFrame({ auto aa = [variable: 10]; });
    assert(destroyed[2] == 0 && variable.id == 2, "variable key");
    reset();
    runInOwnFrame({ insertRefKey(variable); });
    assert(destroyed[2] == 0 && variable.id == 2, "variadic ref key");

    // An rvalue key can still name a variable. The guard then destroys a copy of it, as it destroys
    // a new value.
    bool useVariable = true;
    reset();
    runInOwnFrame({ auto aa = [(useVariable ? variable : makeKey(2)): 10]; });
    assert(destroyed[2] == keyInFlight && variable.id == 2, "conditional key naming a variable");
    reset();
    runInOwnFrame({ auto aa = [(!useVariable ? variable : makeKey(2)): 10]; });
    assert(destroyed[2] == keyInFlight && variable.id == 2, "conditional key with a new value");
    HashKey[2] array;
    array[0].id = 2;
    reset();
    runInOwnFrame({ auto aa = [(useVariable ? array : makeKeys())[0]: 10]; });
    assert(destroyed[2] == keyInFlight && array[0].id == 2, "indexed key naming a variable");

    // The hashing of a key that a constructor builds raises: the key is destroyed once.
    reset();
    runInOwnFrame({ auto aa = [BuiltKey(2): 10]; });
    assert(destroyed[2] == keyInFlight, "constructed key");
    reset();
    runInOwnFrame({ int[BuiltKey] aa = [Wrapper(2): 10]; });
    assert(destroyed[2] == keyInFlight, "constructed key, converted by alias this");
    // This key is a field of an object that outlives the literal, so it keeps its value.
    auto holder = new KeyHolder;
    holder.key.id = 2;
    reset();
    runInOwnFrame({ int[BuiltKey] aa = [HolderReference(holder): 10]; });
    assert(destroyed[2] == 0 && holder.key.id == 2, "key in a class object");
    // The front end destroys the temporary of this key itself, with or without the flag.
    reset();
    runInOwnFrame({ auto aa = [cast(const) BuiltKey(2): 10]; });
    assert(destroyed[2] == 1, "constructed key in a cast");

    // The same keys, with a constructor argument that has a destructor before one that may throw.
    // The front end then puts the argument temporaries in front of the constructor call.
    reset();
    runInOwnFrame({ auto aa = [BuiltKey(makeToken(), mayThrow(2)): 10]; });
    assert(destroyed[2] == keyInFlight, "constructed key, argument temporaries");
    reset();
    runInOwnFrame({ int[BuiltKey] aa = [Wrapper(makeToken(), mayThrow(2)): 10]; });
    assert(destroyed[2] == keyInFlight, "converted by alias this, argument temporaries");
    reset();
    runInOwnFrame({ auto aa = [cast(const) BuiltKey(makeToken(), mayThrow(2)): 10]; });
    assert(destroyed[2] == 1, "constructed key in a cast, argument temporaries");

    // A conditional key gets a guard when an arm needs one: here one arm is that temporary and the
    // other is a variable, which needs none.
    const constant = BuiltKey(2);
    reset();
    runInOwnFrame({ auto aa = [(useVariable ? cast(const) BuiltKey(2) : constant): 10]; });
    assert(destroyed[2] == 1, "conditional key with a constructed key in a cast");
    reset();
    runInOwnFrame({ auto aa = [(!useVariable ? cast(const) BuiltKey(2) : constant): 10]; });
    assert(destroyed[2] == 0 && constant.id == 2, "conditional key naming a constant");
    reset();
    runInOwnFrame({ auto aa = [(!useVariable ? constant : cast(const) BuiltKey(2)): 10]; });
    assert(destroyed[2] == 1, "conditional key with a constructed key in a cast, second arm");
    // Both arms are new keys, though the conditional is an lvalue.
    reset();
    runInOwnFrame({ int[BuiltKey] aa = [(useVariable ? Wrapper(2) : Wrapper(3)): 10]; });
    assert(destroyed[2] == keyInFlight, "conditional key, converted by alias this");
    // The same conditional keys, with argument temporaries in front of the constructor calls.
    reset();
    runInOwnFrame({
        auto aa = [(useVariable ? cast(const) BuiltKey(makeToken(), mayThrow(2)) : constant): 10];
    });
    assert(destroyed[2] == 1, "conditional key in a cast, argument temporaries");
    reset();
    runInOwnFrame({
        int[BuiltKey] aa = [(useVariable ? Wrapper(makeToken(), mayThrow(2))
            : Wrapper(makeToken(), mayThrow(3))): 10];
    });
    assert(destroyed[2] == keyInFlight, "conditional key by alias this, argument temporaries");

    // Without a raise, no part is destroyed before the literal is complete.
    reset();
    {
        auto aa = ["a": Res(1), "b": Res(3)];
        assert(destroyed[1] == 0 && destroyed[3] == 0, "no raise: part destroyed early");
    }
}
