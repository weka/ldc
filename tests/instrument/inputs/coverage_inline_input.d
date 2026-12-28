module inputs.coverage_inline_input;

pragma(inline, true) int twice(int x)
{
    return x * 2;
}

int plusThree(int x)
{
    return x + 3;
}
