// Defines the marker that a module built with -funwind-errors references when it imports Phobos, so
// that linking it against a Phobos built without the flag fails. runtime/CMakeLists.txt compiles it
// into Phobos.
module ldc_phobos_unwind_errors;

pragma(LDC_no_moduleinfo); // not needed; without -funwind-errors the module is empty

version (LDC_UnwindErrors):

// Defined only in a Phobos built with -funwind-errors.
extern (C) __gshared ubyte _d_unwind_errors_phobos;
