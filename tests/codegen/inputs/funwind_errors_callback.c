// Calls cb, so an Error raised in it unwinds through this C frame.
void funwind_errors_call(void (*cb)(void))
{
    cb();
}
