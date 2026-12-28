module inputs.coverage_inline_input;

pragma(inline, true) int twice(int x)
{
    return x * 2;
}
