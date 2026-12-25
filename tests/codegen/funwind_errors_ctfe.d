// Under -funwind-errors, compile-time evaluation runs functions with cleanups as without it,
// including an Exception thrown through a cleanup and caught by the caller.

// RUN: %ldc -c -o- %s
// RUN: %ldc -funwind-errors -c -o- %s

struct Counted
{
    int* count;
    ~this() { if (count !is null) (*count)++; }
}

int cleanupsOnReturn()
{
    int count;
    {
        auto c = Counted(&count);
        scope (exit) count++;
    }
    return count;
}

void raise(ref int count)
{
    auto c = Counted(&count);
    scope (exit) count++;
    throw new Exception("raised");
}

int cleanupsOnThrow()
{
    int count;
    try
        raise(count);
    catch (Exception)
        return count;
    return -1;
}

static assert(cleanupsOnReturn() == 2);
static assert(cleanupsOnThrow() == 2);
