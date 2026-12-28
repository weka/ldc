// The compiler predefines version LDC_UnwindErrors exactly when -funwind-errors is on and
// exceptions are enabled.

// RUN: %ldc -c -o- %s
// RUN: %ldc -c -o- -funwind-errors -d-version=ExpectUnwindErrors %s
// RUN: %ldc -c -o- -betterC -funwind-errors %s

version (ExpectUnwindErrors)
{
    version (LDC_UnwindErrors) {} else static assert(0, "LDC_UnwindErrors expected");
}
else
{
    version (LDC_UnwindErrors) static assert(0, "LDC_UnwindErrors unexpected");
}
