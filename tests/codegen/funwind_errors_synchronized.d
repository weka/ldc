// With -funwind-errors, a nothrow synchronized method releases its monitor when an Error unwinds
// through it, so another thread can enter it afterwards; without the flag the monitor stays held.

// The flagged runs compile druntime's -funwind-errors support into the test, since the default
// druntime is built without the flag.
// RUN: %ldc -run %s
// RUN: %ldc -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s
// RUN: %ldc -O3 -funwind-errors -d-version=UnwindErrors %runtimedir/src/rt/unwind_errors.d -run %s

import core.stdc.stdlib : _Exit;
import core.sync.semaphore : Semaphore;
import core.thread : Thread;
import core.time : msecs, seconds;

class Locked
{
    static int boom(int[] a) nothrow @nogc { return a[a.length]; }
    synchronized int raise(int[] a) nothrow { return boom(a); }
}

void main()
{
    auto locked = new shared Locked;
    int[3] arr;
    try { cast(void) locked.raise(arr[]); } catch (Throwable) {}

    // Notified once the other thread has entered and left the method.
    auto entered = new Semaphore;
    auto other = new Thread({
        try { cast(void) locked.raise(arr[]); } catch (Throwable) {}
        entered.notify();
    });
    other.start();

    // The other thread may still be blocked on the monitor, so leave without joining it. Without the
    // flag a blocked thread and a slow one look the same, so a short wait suffices there.
    version (UnwindErrors)
        _Exit(entered.wait(10.seconds) ? 0 : 1);
    else
        _Exit(entered.wait(500.msecs) ? 1 : 0);
}
