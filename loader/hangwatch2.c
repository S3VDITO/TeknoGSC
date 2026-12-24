// hangwatch2.c - RUNTIME freeze detector (the old HangWatchThread covers only map loads).
//
// The skill-7 hang: the server silently stops mid-game (log freezes, no crash, no fatal) - the
// game thread spins somewhere forever, so SV_Frame never completes and svs.time stops advancing.
// Detector: poll svs.time (0x049EB680) every second; when it stops advancing for FREEZE_TICKS
// polls while the server demonstrably ran before (and no map load is active), snapshot:
//   - every thread's EIP + module (the spin is visible as the same module/offset resampled)
//   - the game thread (EIP inside iw5mp_server.exe .text) resampled 8 times to prove the spin
//   - the game thread's stack top (code addresses on the stack = the native call chain:
//     VM interpreter -> builtin -> our dispatcher etc.)
//   - the GSC VM frame globals (scriptId / funcId / depth / code cursor) - the same values
//     crashcatch dumps: with the game thread stuck INSIDE the interpreter they name the exact
//     script + code offset of the spin; match scriptId against the "[GSC] load" lines of
//     gsc_hook.log (scriptid: lines with TEKNO_GSC_TRACE=1).
// The dump goes to its OWN file (gsc_hook.hangdump.log next to the exe) through a private
// HANDLE: never g_logLock/g_log, so a game thread suspended while holding those can never
// deadlock the dump (a frozen-but-logging log file is worth nothing - the dump must land).
#include "hook_core.h"
#include <tlhelp32.h>

#define H2_SVS_TIME      0x049EB680
#define H2_VM_SCRIPTID   0x01F17B14   // current VM frame: script (canonical string id)
#define H2_VM_FUNCID     0x01F17B10   // current VM frame: function (canonical string id)
#define H2_VM_DEPTH      0x01F3BB7C   // VM thread depth
#define H2_VM_CODECUR    0x01F3E3DC   // VM code cursor (bytecode offset being executed)
#define H2_FREEZE_TICKS  5            // 5 x 1000 ms of svs.time silence = frozen
#define H2_MAX_DUMPS     32           // per process lifetime (was 4: the thread died after the
                                      // first rotation's freeze volley and the pool-probe series
                                      // never survived a second rotation)
#define H2_ENGINE_LO     0x00401000   // iw5mp_server.exe .text (static image base 0x400000)
#define H2_ENGINE_HI     0x007C0000

static HANDLE g_h2File = INVALID_HANDLE_VALUE;
static volatile LONG g_h2Dumps = 0;

// private append-write: our thread only, never the shared log machinery
static void H2Write(const char* s, int n)
{
    if (g_h2File == INVALID_HANDLE_VALUE) return;
    DWORD w; SetFilePointer(g_h2File, 0, NULL, FILE_END); WriteFile(g_h2File, s, (DWORD)n, &w, NULL);
}
static void H2Line(const char* fmt, ...)
{
    char buf[640]; va_list ap; va_start(ap, fmt);
    int n = _vsnprintf(buf, sizeof(buf) - 2, fmt, ap);
    va_end(ap);
    if (n < 0) n = 0; if (n > (int)sizeof(buf) - 2) n = (int)sizeof(buf) - 2;
    buf[n++] = '\r'; buf[n++] = '\n';
    H2Write(buf, n);
}

static void H2OpenFile(void)
{
    char path[MAX_PATH]; GetModuleFileNameA(NULL, path, MAX_PATH);
    char* b = strrchr(path, '\\'); if (b) *b = 0;
    strcat(path, "\\gsc_hook.hangdump.log");
    g_h2File = CreateFileA(path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
}

// safe string deref: committed + readable at [s, s+1] (VirtualQuery, no faults - a raw deref on
// a float/int varpool value would fault and the VEH would log OUR probe as a "crash")
static int H2StrOk(const char* s)
{
    MEMORY_BASIC_INFORMATION mb;
    if ((ULONG_PTR)s <= 0x10000 || (ULONG_PTR)s >= 0x7F000000) return 0;
    if (VirtualQuery((LPCVOID)s, &mb, sizeof(mb)) != sizeof(mb)) return 0;
    if (mb.State != MEM_COMMIT) return 0;
    if (mb.Protect & (PAGE_NOACCESS | PAGE_GUARD)) return 0;
    return (mb.Protect & (PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY)) != 0;
}

// one suspended snapshot of one thread; returns lines written (into out, max 4 lines)
static int H2SnapshotThread(HANDLE h, DWORD tid, char out[4][256])
{
    CONTEXT c; memset(&c, 0, sizeof(c)); c.ContextFlags = CONTEXT_CONTROL | CONTEXT_INTEGER;
    int nl = 0;
    if (!GetThreadContext(h, &c)) return 0;
    // innermost 20 code addresses on the stack (engine / TeknoMW3S / our dll ranges)
    DWORD rets[20]; int found = 0;
    __try {
        for (DWORD i = 0; i < 512 && found < 20; i++)
        {
            DWORD v; if (!ReadProcessMemory(GetCurrentProcess(), (LPCVOID)(c.Esp + i * 4), &v, 4, NULL)) break;
            if ((v >= H2_ENGINE_LO && v < H2_ENGINE_HI) || (v >= 0x10001000 && v < 0x10800000) || (v >= 0x68001000 && v < 0x68100000)) rets[found++] = v;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
    unsigned off; const char* m = ModuleOf(c.Eip, &off);
    int n = _snprintf(out[nl], 256, "  tid %5lu eip=%08X (%s+0x%X) esp=%08X ebp=%08X eax=%08X ecx=%08X edx=%08X", tid, c.Eip, m, off, c.Esp, c.Ebp, c.Eax, c.Ecx, c.Edx);
    nl++;
    if (found)
    {
        n = _snprintf(out[nl], 256, "    rets:"); int k = 0;
        for (; k < found; k++) { if (n > 200) break; n += _snprintf(out[nl] + n, 256 - n - 1, " %08X", rets[k]); }
        nl++;
    }
    return nl;
}

// ---- script-variable pool probe (the parent/child0/child1 exhaustion at high bot counts) ----
// parent pool: VA 0x1CFBB00, 8-byte entries, free marker 0x18 at +4 (allocator 0x4d8b50)
// child pools: VA 0x1D87B00, 16-byte entries, free marker 0x18 at +6 (allocator 0x4d89b0),
//              region0 = entries [0..0xC800), region1 = [0xC800..0x19000)
// Uninitialized .data reads as 0 -> counted separately; last-nonzero index = init extent.
static void H2PoolProbe(void)
{
    static DWORD hwParent = 0, hwC0 = 0, hwC1 = 0;   // high-water marks (the rotation burst peak)
    __try
    {
        // parent
        {
            const BYTE* base = (const BYTE*)(ULONG_PTR)0x01CFBB00;
            DWORD used = 0, free = 0, zero = 0; DWORD lastNonZero = 0;
            for (DWORD i = 0; i < 0x8C000 / 8; i++)
            {
                BYTE t = base[i * 8 + 4];
                if (t == 0x18) free++;
                else if (t == 0) zero++;
                else { used++; lastNonZero = i; }
            }
            if (used > hwParent) hwParent = used;
            H2Line("pool parent: used=%lu free=%lu zero=%lu last-nonzero-entry=%lu (max 71680, hw %lu)", used, free, zero, lastNonZero, hwParent);
            // parent free-chain health (alloc 0x4d8b50 decoded): two parity regions, sentinel
            // heads at entries 0 (even chain, head.next = word[0x1CFBB02]) and 1 (odd, word[0x1CFBB0A]);
            // Sys_Error fires when BOTH heads point at themselves (empty lists). Also histogram
            // byte+4: 0x18=free, 0x10/0x11=value writes, 00=lost-or-empty nodes (the 13k holes).
            {
                const WORD* pw = (const WORD*)(ULONG_PTR)0x1CFBB00;
                for (int region = 0; region < 2; region++)
                {
                    DWORD len = 0; WORD cur = pw[region * 4 + 1];   // head.next of the sentinel entry
                    __try
                    {
                        while (cur != (WORD)region && len < 0x19000)
                        {
                            len++; cur = pw[cur * 4 + 1];   // cur = cur.next
                        }
                    }
                    __except (EXCEPTION_EXECUTE_HANDLER) { len = 0xFFFFFFFF; }
                    H2Line("  parent chain[%d]: head=0x%04X len=%lu", region, pw[region * 4 + 1], len);
                }
                char line2[512]; int n2 = _snprintf(line2, sizeof(line2) - 1, "  parent types:");
                DWORD ph[256]; memset(ph, 0, sizeof(ph));
                for (DWORD i = 0; i < 0x8C000 / 8; i++) ph[base[i * 8 + 4]]++;
                for (int t = 0; t < 256 && n2 < (int)sizeof(line2) - 24; t++)
                    if (ph[t] >= 32 && t != 0x18) n2 += _snprintf(line2 + n2, sizeof(line2) - 1 - n2, " %02X:%lu", t, ph[t]);
                line2[n2++] = '\r'; line2[n2++] = '\n'; H2Write(line2, n2);
            }
        }
        // children + type histogram (which NODE TYPE grows = the leak's shape)
        {
            const BYTE* base = (const BYTE*)(ULONG_PTR)0x01D87B00;
            DWORD used0 = 0, free0 = 0, used1 = 0, free1 = 0, lastNonZero = 0;
            DWORD hist[256]; memset(hist, 0, sizeof(hist));
            for (DWORD i = 0; i < 0x19000; i++)
            {
                BYTE t = base[i * 16 + 6];
                hist[t]++;
                if (t == 0x18) { if (i < 0xC800) free0++; else free1++; }
                else { if (i < 0xC800) used0++; else used1++; if (t) lastNonZero = i; }
            }
            if (used0 > hwC0) hwC0 = used0;
            if (used1 > hwC1) hwC1 = used1;
            H2Line("pool child0: used=%lu free=%lu | child1: used=%lu free=%lu | last-nonzero-entry=%lu (caps 51200 each, hw %lu/%lu)", used0, free0, used1, free1, lastNonZero, hwC0, hwC1);
            char line[512]; int n = _snprintf(line, sizeof(line) - 1, "  types:");
            for (int t = 0; t < 256 && n < (int)sizeof(line) - 24; t++)
                if (hist[t] >= 16 && t != 0x18) n += _snprintf(line + n, sizeof(line) - 1 - n, " %02X:%lu", t, hist[t]);
            line[n++] = '\r'; line[n++] = '\n'; H2Write(line, n);

            // ---- ownership attribution: walk each used node's parent link (+0, u16) up to the
            // root; bucket used-node counts by root. The growing bucket names the leak's owner.
            {
                const WORD* links = (const WORD*)(ULONG_PTR)0x01D87B00;  // +0 = parent u16 (stride 8 words = 16 bytes)
                static DWORD rootUse[0x19000];
                memset(rootUse, 0, sizeof(rootUse));
                for (DWORD i = 0; i < 0x19000; i++)
                {
                    if (base[i * 16 + 6] == 0x18 || base[i * 16 + 6] == 0) continue;
                    DWORD node = i; DWORD depth = 0;
                    while (depth++ < 256)
                    {
                        WORD p = links[node * 8];          // entry+0 = parent id (u16)
                        if (p == 0 || p == 0xFFFF || p >= 0x19000) break;
                        node = p;
                    }
                    rootUse[node]++;
                }
                // top-8 roots by size AND top-6 by GROWTH vs the previous tick (the leak owner)
                static DWORD prevUse[0x19000]; static int prevInit = 0;
                DWORD top[8]; DWORD topn[8]; int tops = 0;
                for (DWORD r = 0; r < 0x19000; r++)
                {
                    if (!rootUse[r]) continue;
                    int k = tops < 8 ? tops++ : 8;
                    while (k > 0 && topn[k-1] < rootUse[r]) { if (k < 8) { top[k] = top[k-1]; topn[k] = topn[k-1]; } k--; }
                    if (k < 8) { top[k] = r; topn[k] = rootUse[r]; }
                }
                n = _snprintf(line, sizeof(line) - 1, "  roots:");
                for (int k = 0; k < tops && k < 8 && n < (int)sizeof(line) - 32; k++)
                    n += _snprintf(line + n, sizeof(line) - 1 - n, " r%lu:%lu", top[k], topn[k]);
                line[n++] = '\r'; line[n++] = '\n'; H2Write(line, n);

                // biggest root: dump its node + sample its direct children (what IS this tree?)
                if (tops > 0 && topn[0] > 100)
                {
                    DWORD R = top[0];
                    const BYTE* rn = base + R * 16;
                    H2Line("  root r%lu: type=%02X val=%02X%02X%02X%02X%02X%02X%02X%02X par=%u c0=%u c1=%u",
                          R, rn[6], rn[8], rn[9], rn[10], rn[11], rn[12], rn[13], rn[14], rn[15],
                          links[R * 8], links[R * 8 + 1], links[R * 8 + 2]);
                    DWORD chType[256]; memset(chType, 0, sizeof(chType));
                    DWORD shown = 0;
                    for (DWORD i = 0; i < 0x19000 && shown < 12; i++)
                    {
                        if (base[i * 16 + 6] == 0x18 || base[i * 16 + 6] == 0) continue;
                        if (links[i * 8] != (WORD)R) continue;
                        chType[base[i * 16 + 6]]++;
                        if (shown < 8)
                        {
                            const BYTE* cn = base + i * 16;
                            H2Line("    child[%lu] t=%02X v=%02X%02X%02X%02X%02X%02X%02X%02X", i,
                                  cn[6], cn[8], cn[9], cn[10], cn[11], cn[12], cn[13], cn[14], cn[15]);
                        }
                        shown++;
                    }
                    n = _snprintf(line, sizeof(line) - 1, "  rootkids:");
                    for (int t = 0; t < 256 && n < (int)sizeof(line) - 24; t++)
                        if (chType[t]) n += _snprintf(line + n, sizeof(line) - 1 - n, " %02X:%lu", t, chType[t]);
                    line[n++] = '\r'; line[n++] = '\n'; H2Write(line, n);
                }
                // ---- level-tree attribution (pool-leak hunt): for every used node walk the
                // parent chain to its root; if the chain passes a DIRECT child of the top root
                // (a level-field), count the node into that field's subtree size. Single pass
                // over the pool, no child-pointer walk (child cycles cannot hang this).
                // Node layout (hangdump-verified): +0 parent, +2 firstChild, +4 nextSibling,
                // +6 type, +8 nameId(u16), +8..15 value.
                Log("H2PP: attribution phase (top root %lu, %lu nodes)", top[0], topn[0]);
                if (tops > 0 && topn[0] > 1000)
                {
                    DWORD R = top[0];
                    DWORD kidId[64]; DWORD kidSz[64]; WORD kidName[64]; int nk = 0;
                    for (DWORD i = 0; i < 0x19000 && nk < 64; i++)
                    {
                        if (base[i * 16 + 6] == 0x18 || base[i * 16 + 6] == 0) continue;
                        if (links[i * 8] != (WORD)R) continue;
                        kidId[nk] = i; kidName[nk] = *(const WORD*)(base + i * 16 + 8); kidSz[nk] = 0; nk++;
                    }
                    Log("H2PP: %d direct kids of root %lu", nk, R);
                    for (DWORD i = 0; i < 0x19000; i++)
                    {
                        BYTE t2 = base[i * 16 + 6];
                        if (t2 == 0x18 || t2 == 0) continue;
                        DWORD node = i; DWORD depth = 0; int counted = 0;
                        while (depth++ < 256)
                        {
                            for (int k2 = 0; k2 < nk; k2++)
                                if (kidId[k2] == node) { kidSz[k2]++; counted = 1; break; }
                            if (counted) break;
                            WORD p = links[node * 8];
                            if (p == 0 || p == 0xFFFF || p >= 0x19000) break;
                            node = p;
                        }
                    }
                    Log("H2PP: kid walk done");
                    // sort by size desc (insertion, top 10) and print with names
                    static DWORD prevKidId[64]; static DWORD prevKidSz[64]; static int prevKidInit = 0;
                    for (int a = 1; a < nk; a++)
                    {
                        DWORD id = kidId[a]; DWORD sz = kidSz[a]; WORD nm = kidName[a];
                        int b = a - 1;
                        while (b >= 0 && kidSz[b] < sz) { kidId[b+1] = kidId[b]; kidSz[b+1] = kidSz[b]; kidName[b+1] = kidName[b]; b--; }
                        kidId[b+1] = id; kidSz[b+1] = sz; kidName[b+1] = nm;
                    }
                    n = _snprintf(line, sizeof(line) - 1, "  topfields (root %lu):", R);
                    for (int a = 0; a < nk && a < 10 && n < (int)sizeof(line) - 72; a++)
                    {
                        const char* fn2 = "?";
                        __try { fn2 = ((const char* (__cdecl*)(int))(ULONG_PTR)0x4D7990)((int)kidName[a]); if (!fn2 || !fn2[0]) fn2 = "?"; } __except (EXCEPTION_EXECUTE_HANDLER) { fn2 = "?"; }
                        LONG gr = 0;
                        if (prevKidInit) for (int p = 0; p < 64; p++) if (prevKidId[p] == kidId[a]) { gr = (LONG)kidSz[a] - (LONG)prevKidSz[p]; break; }
                        n += _snprintf(line + n, sizeof(line) - 1 - n, " %lu[%s]=%lu(%+ld)", kidId[a], fn2, kidSz[a], gr);
                    }
                    line[n++] = '\r'; line[n++] = '\n'; H2Write(line, n);
                    Log("H2PP: topfields printed");
                    if (prevKidInit) { for (int a = 0; a < nk; a++) { prevKidId[a] = kidId[a]; prevKidSz[a] = kidSz[a]; } }
                    else { for (int a = 0; a < nk; a++) { prevKidId[a] = kidId[a]; prevKidSz[a] = kidSz[a]; } prevKidInit = 1; }
                }
                if (prevInit)
                {
                    DWORD gtop[6]; LONG gval[6]; int gs = 0; LONG net = 0;
                    for (DWORD r = 0; r < 0x19000; r++)
                    {
                        if (!rootUse[r] && !prevUse[r]) continue;
                        LONG d = (LONG)rootUse[r] - (LONG)prevUse[r]; net += d;
                        if (d <= 40) continue;                     // noise floor
                        int k = gs < 6 ? gs++ : 6;
                        while (k > 0 && gval[k-1] < d) { if (k < 6) { gtop[k] = gtop[k-1]; gval[k] = gval[k-1]; } k--; }
                        if (k < 6) { gtop[k] = r; gval[k] = d; }
                    }
                    n = _snprintf(line, sizeof(line) - 1, "  growth: net=%ld", net);
                    for (int k = 0; k < gs && k < 6 && n < (int)sizeof(line) - 32; k++)
                        n += _snprintf(line + n, sizeof(line) - 1 - n, " r%lu:+%ld", gtop[k], gval[k]);
                    line[n++] = '\r'; line[n++] = '\n'; H2Write(line, n);
                }
                memcpy(prevUse, rootUse, sizeof(rootUse)); prevInit = 1;
            }
        }
        H2Line("pool counters: alloc-total=%lu free-total=%lu | hints c0=%lu c1=%lu | svs.time=%lu",
              *(volatile DWORD*)(ULONG_PTR)0x1F17B38, *(volatile DWORD*)(ULONG_PTR)0x1F17B3C,
              *(volatile DWORD*)(ULONG_PTR)0x1F3BB60, *(volatile DWORD*)(ULONG_PTR)0x1F3BB68,
              *(volatile DWORD*)(ULONG_PTR)H2_SVS_TIME);

        // dvar ground truth: bots_add / sv_maxclients current+latched (who really drives the bot count)
        {
            extern void* DvarFindVar(const char* name);   // addtestclient.c (0x51D290)
            const char* names[2] = { "bots_add", "sv_maxclients" };
            for (int d = 0; d < 2; d++)
            {
                void* dv = DvarFindVar(names[d]);
                if (!dv) { H2Line("dvar %s: <missing>", names[d]); continue; }
                BYTE* p = (BYTE*)dv;
                BYTE t = p[8];
                if (t == 5 || t == 6)
                    H2Line("dvar %s: type=%u current=%d latched=%d", names[d], t,
                          *(volatile int*)(ULONG_PTR)(p + 0x0C), *(volatile int*)(ULONG_PTR)(p + 0x1C));
                else
                {
                    const char* s = *(const char* const*)(ULONG_PTR)(p + 0x0C);
                    char cur[64]; cur[0] = 0;
                    if (s) { for (int k = 0; k < 60 && s[k]; k++) cur[k] = s[k], cur[k+1] = 0; }
                    H2Line("dvar %s: type=%u str=[%s]", names[d], t, cur);
                }
            }
        }
    }
    __except (EXCEPTION_EXECUTE_HANDLER) { Log("H2PP: EXCEPTION code=%08X (probe aborted)", GetExceptionCode()); H2Line("pool probe faulted"); }
}

static DWORD WINAPI HangWatch2Thread(LPVOID p)
{
    (void)p;
    Sleep(20000);   // let the server come up; svs.time advancing is the arm signal anyway
    H2OpenFile();
    if (g_h2File == INVALID_HANDLE_VALUE) return 0;
    H2Line("hangwatch2: runtime freeze detector armed (poll 1000 ms, trigger %d ticks)", H2_FREEZE_TICKS);
    Log("hangwatch2: runtime freeze detector armed (dump file gsc_hook.hangdump.log)");

    DWORD lastTime = 0, lastShown = 0; LONG silence = 0; int armed = 0; int probeTick = 0;
    for (;;)
    {
        Sleep(1000);
        if (g_h2Dumps >= H2_MAX_DUMPS) return 0;
        // adaptive cadence: 5 s while a map load/rotation is active (the spawn-storm burst
        // lives inside the load window and a 30 s probe misses its peak), else 30 s
        int period = g_loadActive ? 5 : 30;
        if (++probeTick >= period) { probeTick = 0; H2PoolProbe(); }
        DWORD t = 0;
        __try { t = *(volatile DWORD*)(ULONG_PTR)H2_SVS_TIME; } __except (EXCEPTION_EXECUTE_HANDLER) { continue; }
        if (g_loadActive) { silence = 0; continue; }   // map load has its own watchdog
        if (t != lastTime)
        {
            if (!armed && t - lastShown < 60000) armed = 1;   // time flowing in ~1 s steps: server alive
            lastShown = t; lastTime = t; silence = 0;
            continue;
        }
        lastTime = t;
        if (!armed) continue;
        silence++;
        if (silence < H2_FREEZE_TICKS) continue;
        silence = 0;
        LONG dumpNo = InterlockedIncrement(&g_h2Dumps);
        H2Line("== FROZEN #%ld: svs.time=%lu unchanged for %d s (load %sactive) - dumping threads", dumpNo, t, H2_FREEZE_TICKS, g_loadActive ? "" : "in");
        Log("hangwatch2: FROZEN #%ld: svs.time=%lu unchanged %d s - dumping threads to gsc_hook.hangdump.log", dumpNo, t, H2_FREEZE_TICKS);

        // VM frame globals first (valid whenever the game thread is inside the interpreter)
        DWORD vmScript = 0, vmFunc = 0, vmDepth = 0, vmCur = 0;
        __try {
            vmScript = *(volatile DWORD*)(ULONG_PTR)H2_VM_SCRIPTID;
            vmFunc   = *(volatile DWORD*)(ULONG_PTR)H2_VM_FUNCID;
            vmDepth  = *(volatile DWORD*)(ULONG_PTR)H2_VM_DEPTH;
            vmCur    = *(volatile DWORD*)(ULONG_PTR)H2_VM_CODECUR;
        } __except (EXCEPTION_EXECUTE_HANDLER) {}
        H2Line("  VM frame: scriptId=%08lX funcId=%08lX depth=%lu codecur=%08lX (match scriptId vs the scriptid:/[GSC] load lines in gsc_hook.log)", vmScript, vmFunc, vmDepth, vmCur);

        int this = GetCurrentThreadId(); DWORD pid = GetCurrentProcessId();
        DWORD gameTid = 0, gameEip = 0;
        HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
        if (snap != INVALID_HANDLE_VALUE)
        {
            THREADENTRY32 te; memset(&te, 0, sizeof(te)); te.dwSize = sizeof(te);
            for (BOOL ok = Thread32First(snap, &te); ok; ok = Thread32Next(snap, &te))
            {
                if (te.th32OwnerProcessID != pid || te.th32ThreadID == (DWORD)this) continue;
                HANDLE h = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT, FALSE, te.th32ThreadID);
                if (!h) continue;
                if (SuspendThread(h) != (DWORD)-1)
                {
                    char out[4][256]; int nl = H2SnapshotThread(h, te.th32ThreadID, out);
                    // game thread = the one in the engine's .text
                    unsigned off; const char* m = NULL;
                    { CONTEXT c; memset(&c, 0, sizeof(c)); c.ContextFlags = CONTEXT_CONTROL; if (GetThreadContext(h, &c)) { m = ModuleOf(c.Eip, &off); if (!strcmp(m, "iw5mp_server.exe") || (c.Eip >= H2_ENGINE_LO && c.Eip < H2_ENGINE_HI)) { gameTid = te.th32ThreadID; gameEip = c.Eip; } } }
                    ResumeThread(h);
                    for (int i = 0; i < nl; i++) H2Line("%s", out[i]);
                }
                CloseHandle(h);
            }
            CloseHandle(snap);
        }
        // prove the spin: resample the game thread 8 times
        if (gameTid)
        {
            H2Line("  resampling game thread %lu (eip was %08X):", gameTid, gameEip);
            for (int k = 0; k < 8; k++)
            {
                Sleep(300);
                HANDLE h = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT, FALSE, gameTid);
                if (!h) break;
                if (SuspendThread(h) != (DWORD)-1)
                {
                    CONTEXT c; memset(&c, 0, sizeof(c)); c.ContextFlags = CONTEXT_CONTROL;
                    if (GetThreadContext(h, &c))
                    {
                        unsigned off; const char* m = ModuleOf(c.Eip, &off);
                        H2Line("    #%d eip=%08X (%s+0x%X) esp=%08X", k, c.Eip, m, off, c.Esp);
                    }
                    ResumeThread(h);
                }
                CloseHandle(h);
            }
        }
        else H2Line("  (no thread found inside the engine's .text at dump time)");

        // ---- decode: varpool canonical strings for low ids. SL_Get(type, id): entry = base + ((type&1)*0xC800 + id)*16
        // child0 (even type) = pair/number entries (entry[0] = value/funcAddr - dump as hex); child1 (odd type) =
        // STRING entries (entry[0] = char*): script paths AND function names live here. The VM frame's
        // scriptId/funcId are canonical STRING ids -> child1. Deref guarded with VirtualQuery (committed, readable,
        // PAGE_NOACCESS-free) - a raw deref faults on float/int entries and the VEH would log OUR probe as a fault.
        {
            BYTE* base = (BYTE*)(ULONG_PTR)0x1D87B00;
            H2Line("  varpool hdr: child0 hint=%lu child1 hint=%lu", *(volatile DWORD*)(ULONG_PTR)0x1F3BB60, *(volatile DWORD*)(ULONG_PTR)0x1F3BB68);
            DWORD h0 = *(volatile DWORD*)(ULONG_PTR)0x1F3BB60; DWORD used = 0;
            __try { if (h0 > 0 && h0 < 0xC800) for (DWORD i = 1; i < h0; i++) if (base[i * 16 + 6] != 0x18) used++; } __except (EXCEPTION_EXECUTE_HANDLER) {}
            H2Line("  varpool child0: used-below-hint = %lu / %lu", used, h0);
            // safe deref: committed + readable at [s, s+1]
            #define H2_STR_OK(s) ({ int ok = 0; SYSTEM_INFO si; GetSystemInfo(&si); (void)si; MEMORY_BASIC_INFORMATION mb; if ((ULONG_PTR)(s) > 0x10000 && (ULONG_PTR)(s) < 0x7F000000 && VirtualQuery((LPCVOID)(s), &mb, sizeof(mb)) == sizeof(mb) && mb.State == MEM_COMMIT && (mb.Protect & (PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY)) && !(mb.Protect & PAGE_GUARD)) ok = 1; ok; })
            for (DWORD id = 1; id <= 320; id++)
            {
                __try {
                    BYTE* e0 = base + id * 16;                 // child0: pair/number
                    BYTE* e1 = base + (0xC800 + id) * 16;      // child1: string
                    if (e0[6] != 0x18)
                    {
                        DWORD v = *(volatile DWORD*)(ULONG_PTR)e0;
                        H2Line("  vp0[%3lu] %02X%02X%02X%02X%02X%02X val=%08X", id, e0[0], e0[1], e0[2], e0[3], e0[4], e0[5], v);
                    }
                    if (e1[6] != 0x18)
                    {
                        const char* s = *(const char* volatile*)(ULONG_PTR)e1;
                        char txt[96]; int k = 0;
                        if (H2StrOk(s)) { __try { for (; k < 90 && s[k]; k++) { unsigned char ch = (unsigned char)s[k]; if (ch < 0x20 || ch >= 0x7F) break; txt[k] = (char)ch; } } __except (EXCEPTION_EXECUTE_HANDLER) { k = 0; } }
                        txt[k] = 0;
                        if (k >= 2) H2Line("  vp1[%3lu] '%s'", id, txt);
                        else H2Line("  vp1[%3lu] (non-string entry, ptr %08X)", id, (unsigned)(ULONG_PTR)s);
                    }
                } __except (EXCEPTION_EXECUTE_HANDLER) { break; }
            }
        }
        // the last 8 far-call resolves (farlog.c's ring) - the loop re-resolving the same pair shows 8x
        { extern void FarLogDumpRing2(void); FarLogDumpRing2(); }
        // far-call rate: two counter reads 1 s apart -> iterations/sec of the stuck loop
        { extern volatile LONG g_farfnCount; LONG a = g_farfnCount; Sleep(1000); LONG b = g_farfnCount; H2Line("  farfn rate: %ld calls/sec (total %ld)", b - a, b); }
        H2Line("== FROZEN #%ld done", dumpNo);
        // flush: the file handle is private; a forced final write keeps the tail durable even if the
        // process is killed mid-dump - FlushFileBuffers each line would be slow, one at the end is fine
        FlushFileBuffers(g_h2File);
    }
    return 0;
}

void InstallHangWatch2(void)
{
    char v[8]; DWORD nv = GetEnvironmentVariableA("GSC_HANGWATCH2", v, sizeof(v) - 1);
    if (nv > 0 && nv < sizeof(v) && v[0] == '0') { Log("hangwatch2: OFF (GSC_HANGWATCH2=0)"); return; }
    HANDLE ht = CreateThread(NULL, 0, HangWatch2Thread, NULL, 0, NULL);
    if (ht) CloseHandle(ht); else Log("hangwatch2: thread failed to start");
}
