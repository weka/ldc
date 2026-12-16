/**
 * Records, for `-ctfe-coverage=<file>`, the source lines the compile interpreted at compile time:
 * where each CTFE evaluation starts and the declaration of each function it interprets. These are
 * the locations of `--ftime-trace`'s "CTFE start" and "CTFE func" events, so coverage tools get
 * them without a profile that, at granularity 0, runs to gigabytes.
 *
 * Recording uses a separate malloc'd table and does no output until the compile ends, so the option
 * does not change what the compiler emits.
 */
module dmd.ctfecoverage;

import core.stdc.stdlib : calloc, free, qsort;
import core.stdc.string : strcmp, strlen;

import dmd.common.outbuffer;
import dmd.location;
import dmd.root.rmem : Mem;
import dmd.utils : writeFile;

private struct Entry
{
    const(char)* file;
    uint line;
}

private __gshared const(char)* outputFile;
private __gshared Entry* table;
private __gshared size_t capacity;  // a power of two, or 0
private __gshared size_t count;

/// Turns recording on, to be written to `name` at the end of the compile.
extern (C++) void setCtfeCoverageFile(const(char)* name) nothrow @nogc
{
    outputFile = name;
}

/// Records that the compile interpreted the line of `loc`.
void recordCtfeLine(ref const Loc loc) nothrow @nogc
{
    if (!outputFile)
        return;
    const file = loc.filename;
    const line = loc.linnum;
    if (!file || !line)
        return;
    if (2 * (count + 1) > capacity)
        grow();
    auto e = slot(table, capacity, file, line);
    if (!e.file)
    {
        *e = Entry(file, line);
        count++;
    }
}

/// Writes the file `-ctfe-coverage=` names: one `<file>:<line>` per line, sorted, each once.
/// Files are named as in the compiler's locations: a string mixin's code is `<file>-mixin-<line>`.
void emitCtfeCoverage()
{
    if (!outputFile)
        return;

    auto entries = cast(Entry*) Mem.check(calloc(count + 1, Entry.sizeof));
    size_t n = 0;
    foreach (ref e; table[0 .. capacity])
    {
        if (e.file)
            entries[n++] = e;
    }
    qsort(entries, n, Entry.sizeof, &compareEntries);

    OutBuffer buf;
    foreach (i, ref e; entries[0 .. n])
    {
        // One file can have several pointers to its name, so equal entries can still be adjacent.
        if (i && compareEntries(&entries[i - 1], &e) == 0)
            continue;
        buf.writestring(e.file);
        buf.writeByte(':');
        buf.print(e.line);
        buf.writenl();
    }
    free(entries);

    writeFile(Loc.initial, outputFile[0 .. strlen(outputFile)], buf[]);
}

private:

extern (C) int compareEntries(const void* a, const void* b) nothrow @nogc
{
    auto x = cast(const(Entry)*) a;
    auto y = cast(const(Entry)*) b;
    if (const c = strcmp(x.file, y.file))
        return c;
    return (x.line > y.line) - (x.line < y.line);
}

Entry* slot(Entry* t, size_t cap, const(char)* file, uint line) nothrow @nogc
{
    size_t h = (cast(size_t) file ^ line) * cast(size_t) 0x9E3779B97F4A7C15UL;
    size_t i = (h ^ (h >> (size_t.sizeof * 4))) & (cap - 1);
    while (t[i].file && (t[i].file != file || t[i].line != line))
        i = (i + 1) & (cap - 1);
    return &t[i];
}

void grow() nothrow @nogc
{
    const newCap = capacity ? 2 * capacity : 1024;
    auto newTable = cast(Entry*) Mem.check(calloc(newCap, Entry.sizeof));
    foreach (ref e; table[0 .. capacity])
    {
        if (e.file)
            *slot(newTable, newCap, e.file, e.line) = e;
    }
    free(table);
    table = newTable;
    capacity = newCap;
}
