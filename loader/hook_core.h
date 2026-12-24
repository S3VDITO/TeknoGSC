// hook_core.h - detours for the IW5 scriptparsetree loader (TeknoMW3 1.4.382).
//
// Engine facts (from Ghidra, iw5mp_server.exe, image base 0x400000, no relocation):
//
//   Scr_LoadScript(char*)                      0x4D7080  (cdecl int)
//     -> FUN_004d6f30(SL_id)                   0x4D6F30  lookup-or-create script record
//        -> FUN_004d6b10                       0x4D6B10  load: deserialize, then imports
//           -> FUN_004de8d0(char* name)        0x4DE8D0  deserializer
//                DB_FindXAssetHeader(0x27,n,1)  @0x4DE8DE -> 0x455860  returns SptHeader*
//                DB_AssetLoading(0x27,n)       @0x4DE8E8 -> 0x455A40  true = still streaming
//                DB_ReadRawFile(rawfile,dst,l) @0x4DE92B -> 0x4589D0  streams the stack map
//                then walks bytecode at dataEnd+1 .. dataEnd+fieldC, patching far calls
//
// Asset header (SptHeader), observed live:
//   +0  SL name id      +4 compressed stack len    +8 stack len (ReadRaw reads len2+1)
//   +0xC code len       +0x10 rawfile handle/base  +0x14 end of stack = code start (OP_End marker)
//
// Override protocol: if custom_scripts\<name> exists, Find parks the stack (and optional
// <name>.code), ReadRaw overwrites its destination with ours, and the bytecode is either
// patched in place (fits the stock slot) or placed in its own RX block (header clone).
//
// Brand-new scripts (no fastfile asset): the engine returns a placeholder (len2=0). We
// clone the header of the largest real stock asset seen so far (valid fastfile handle),
// point dataEnd at our own RX code block, and answer "not loading" in the AssetLoading
// hook so the engine streams the stack through ReadRaw (which we overwrite). Such scripts
// must be loaded BEFORE the first script that references them (see _preload.txt).

#ifndef GSC_HOOK_CORE_H
#define GSC_HOOK_CORE_H

#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
#include <stdarg.h>

typedef void* (__cdecl *FindAssetFn)(int type, int nameSL, int wait);
typedef unsigned char (__cdecl *AssetLoadingFn)(int type, const char* name);
typedef void  (__cdecl *ReadRawFileFn)(void* rawfile, void* dst, int len);
typedef int   (__cdecl *LoadScriptStubFn)(const char* name);

static FindAssetFn     g_orig        = NULL;
static AssetLoadingFn  g_origReady   = NULL;
static ReadRawFileFn   g_origReadRaw = NULL;

static HANDLE g_heap = NULL;
#ifndef GSC_HOOK_CORE_IMPL
#define GSC_HOOK_CORE_IMPL 1
extern HANDLE g_log;
#endif
static CRITICAL_SECTION g_lock;
static LONG g_hits = 0, g_served = 0;
static char  g_root[MAX_PATH] = "custom_scripts";
extern char g_curMap[64];   // defined in d3d9.c: the map script the engine fetched last (maps/mp/<map>), see HookFindAsset

typedef struct SptHeader {
    unsigned int name;      // +0
    unsigned int len;       // +4  compressed stack length
    unsigned int len2;      // +8  stack length (ReadRaw reads len2+1)
    unsigned int fieldC;    // +0xC code length (bytes after the OP_End marker)
    unsigned int data;      // +0x10 rawfile handle / asset base
    unsigned int dataEnd;   // +0x14 end of stack; code marker at dataEnd, code at dataEnd+1
} SptHeader;

static int g_readyDbg = 0;
static char        g_readyName[128] = {0};
static volatile LONG g_readyIsNew = 0;
static BYTE*       g_pendingStack = NULL;  static DWORD g_pendingStackLen = 0;
static BYTE*       g_pendingCode  = NULL;  static DWORD g_pendingCodeLen  = 0;
static SptHeader*  g_pendingHeader = NULL;
static BOOL        g_pendingCodeOver = FALSE;
static char         g_pendingName[96] = "";     // engine name of the script being parked (for the console line)
static SptHeader*  g_templateHeader = NULL;
// iw5bw-port: the template record's zone span (for the ghost-site detection in farlog.c).
// Defined in d3d9.c (this header's statics are per-TU; d3d9.obj owns the real template).
unsigned TplSpanLo(void);
unsigned TplSpanHi(void);
void TplSpanSet(unsigned lo, unsigned hi);
// iw5bw-port: the resolved address of maps/mp/bots/_bw_stub::bw_stub - the redirect target for
// placeholder-bound pair lookups (see the p90guard comment below). Static in this header =
// shared by the guard and the build path (both run in the d3d9.obj TU).
static unsigned g_stubFuncAddr = 0;
static unsigned StubFuncAddrGet(void) { return g_stubFuncAddr; }
static void StubFuncAddrSet(unsigned a) { g_stubFuncAddr = a; }
static const char* g_dumpName = "maps/mp/gametypes/dm";
static volatile LONG g_dumpArmed = 0;

// preload of brand-new scripts
static BYTE  g_loadScriptStub[16];
static LONG  g_preloadListLoaded = 0;
static LONG  g_preloadDone = 0;
// set once the stock maps/mp/_utility has finished loading (Scr_LoadScript for it returned); the
// Bot Warfare scripts reference stock scripts by slot number, and those slots only resolve once
// the stock script has registered its name in the engine string table.
static LONG  g_stockUtilityLoaded = 0;
static char  g_preloadList[64][96];
static int   g_preloadCount = 0;

// ---- CRT-free logging (a FILE* opened on another CRT crashes in msvcrt). ----
// Log() is called from the game thread, the VM, our keeper thread, VEH handlers and CRT exit
// paths. _vsnprintf takes CRT locks; two threads inside it plus an exit()/exception on a third
// deadlocked the whole process ("alive but dead"). Serialise every call and never let a VEH-time
// Log block: a dedicated CS with a spin count, and the formatting itself is CRT-free for the common
// case (strings/ints/hex) via a tiny formatter; %s of a possibly-bad pointer is guarded.
static CRITICAL_SECTION g_logLock; static LONG g_logLockInit = 0;
static void LogLockInit(void) { if (InterlockedCompareExchange(&g_logLockInit, 1, 0) == 0) { InitializeCriticalSectionAndSpinCount(&g_logLock, 4000); g_logLockInit = 2; } else { while (g_logLockInit != 2) Sleep(0); } }
// ---- asynchronous log writer ---------------------------------------------------------------------------
// LogRaw() used to WriteFile synchronynchronously ON THE CALLING THREAD - i.e. the game thread: with 10
// bots and the engine's console mirrored into gsc_hook.log (conlog.c) that was ~50 WriteFile calls a
// second on the game thread, plus bursts of a few hundred lines (a `status` dump = 7 lines x 10 players)
// - felt as "подлагивает" in game (session 2026-12-22 13:46). Now: a lock-free ring (one writer at a
// time, the formatting lock above already serialises callers), a low-priority thread does the WriteFile;
// LogRaw never blocks. On process exit (DLL_PROCESS_DETACH / ExitProcess hooks) LogFlush() drains.
#define LOGBUF_SIZE (4 << 20)
static BYTE*  g_logBuf = NULL; static volatile LONG g_logHead = 0, g_logTail = 0; static volatile LONG g_logWriter = 0, g_logDropped = 0;
static HANDLE g_logEvent = NULL;
static DWORD WINAPI LogWriterThread(LPVOID p)
{
    (void)p; SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
    for (;;)
    {
        LONG head = g_logHead, tail = g_logTail;
        if (tail == head) { WaitForSingleObject(g_logEvent, 50); continue; }
        // write the valid region only: [tail, head), one or two chunks; advance by what was really written.
        // (The first async build retried a chunk forever on a partial WriteFile and the log froze at fetch #285.)
        LONG n = (tail < head) ? (head - tail) : (LOGBUF_SIZE - tail);
        DWORD written = 0;
        BOOL ok = (g_log != INVALID_HANDLE_VALUE) && WriteFile(g_log, g_logBuf + tail, n, &written, NULL);   // FILE_APPEND_DATA: appends, no seek
        if (!ok || written == 0) { Sleep(20); continue; }   // disk busy / handle gone: try again, never lose data
        InterlockedExchange(&g_logTail, (tail + (LONG)written) % LOGBUF_SIZE);
        if (written < (DWORD)n) Sleep(0);                    // partial: the rest right away
    }
    return 0;
}
static void LogStartWriter(void)
{
    if (g_log == INVALID_HANDLE_VALUE) return;
    if (InterlockedCompareExchange(&g_logWriter, 1, 0) == 0)
    {
        g_logEvent = CreateEventA(NULL, FALSE, FALSE, NULL);   // auto-reset: one wake-up per signal
        HANDLE h = CreateThread(NULL, 0, LogWriterThread, NULL, 0, NULL);
        if (h) CloseHandle(h); else InterlockedExchange(&g_logWriter, 2);
    }
}
static void LogFlush(void)
{
    // called from the exit paths: drain what the writer has not written yet (synchronous, we are leaving)
    if (!g_logBuf) return;
    for (int spin = 0; spin < 200 && g_logTail != g_logHead; spin++) Sleep(5);
    LONG head = g_logHead, tail = g_logTail;
    if (tail != head && g_log != INVALID_HANDLE_VALUE)
    {
        DWORD written = 0;
        if (tail < head) WriteFile(g_log, g_logBuf + tail, head - tail, &written, NULL);
        else { WriteFile(g_log, g_logBuf + tail, LOGBUF_SIZE - tail, &written, NULL); WriteFile(g_log, g_logBuf, head, &written, NULL); }
        g_logTail = head;
    }
}
static void LogRawSync(const char* s, int n) { if (g_log == INVALID_HANDLE_VALUE) return; DWORD written; SetFilePointer(g_log, 0, NULL, FILE_END); WriteFile(g_log, s, n, &written, NULL); }
static void LogRaw(const char* s, int n)
{
    if (g_log == INVALID_HANDLE_VALUE) return;
    // DEFAULT synchronous: the async writer (opt-in: GSC_LOGLINE_ASYNC=1) hung the map load at fetch #285
    // (log frozen, minidump written, process alive but dead - 2026-12-22 14:0x, not yet understood: the
    // writer thread + the exception handler / hang watchdog interact). The real lag fix is elsewhere:
    // the status-table noise is filtered (conlog.c) and the per-decision debug lines are off by default.
    if (GetEnvironmentVariableA("GSC_LOGLINE_ASYNC", NULL, 0) <= 0) { LogRawSync(s, n); return; }
    if (!g_logBuf) { g_logBuf = (BYTE*)VirtualAlloc(NULL, LOGBUF_SIZE, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE); if (!g_logBuf) { DWORD w; WriteFile(g_log, s, n, &w, NULL); return; } }
    // The writer thread is started by LogStartWriter() AFTER DllMain (from d3d9.c HookTeknoThread): the very
    // first Log() calls happen inside DllMain (DLL_PROCESS_ATTACH), and CreateThread from there - with the
    // static CRT's thread start routine needing the loader lock - killed the process with exit 0 right after
    // "Scripts initialized" (smoke lag-fix / test B). Until the writer exists, lines are buffered.
    if (g_logWriter == 2) { return; }   // writer failed to start: drop (never block the game thread)
    LONG head = g_logHead; LONG tail = g_logTail;
    LONG free = (tail - head - 1 + LOGBUF_SIZE) % LOGBUF_SIZE;
    if ((LONG)n > free) { InterlockedIncrement(&g_logDropped); return; }   // the writer is behind: drop, never block the game thread
    LONG first = (head + n <= LOGBUF_SIZE) ? n : (LOGBUF_SIZE - head);
    memcpy(g_logBuf + head, s, first); if (n > first) memcpy(g_logBuf, s + first, n - first);
    InterlockedExchange(&g_logHead, (head + n) % LOGBUF_SIZE);
    if (g_logEvent) SetEvent(g_logEvent);
}
void ConPrint(const char* fmt, ...);   // conlog.c: print into the server console
// hang-watchdog state (the thread itself is defined further down): every log line is progress too, and the
// engine's own "Server started - map" line ends the map load the watchdog watches over. DEFINED in d3d9.c:
// this header is included by every loader .c file and a `static` here would be one variable per TU (the
// first watchdog build learned that the hard way - it only saw the lines of its own TU). The map-load
// counter and the readraw diagnostic arm are shared for the same reason.
extern volatile LONG g_progress; extern volatile LONG g_loadActive; extern volatile DWORD g_progressTick;
extern LONG g_mapLoads; extern int g_hitArmed; extern DWORD g_hitArmLen;   // arm = report a raw read of exactly this length that finds no parked stack
static void NoteProgress(void) { InterlockedIncrement(&g_progress); g_progressTick = GetTickCount(); }

static void Log(const char* fmt, ...)
{
    if (g_log == INVALID_HANDLE_VALUE) return;
    // PLAY vs TRACE. Log() is a synchronous WriteFile on the calling (game) thread; the loader's
    // diagnostics (every script fetch, every far call, every bot dispatcher call) added up to
    // hundreds of writes a second with 10 bots - the in-game lag a player reported. The prefixes
    // below are the diagnostic lines; they are written only with TEKNO_GSC_TRACE=1 in the server's
    // environment. Everything else - [GSC] load lines, "gsc: BOTS:" lifecycle, errors, crashes -
    // is always written.
    static int s_trace = -1;
    if (s_trace < 0) s_trace = GetEnvironmentVariableA("TEKNO_GSC_TRACE", NULL, 0) > 0;
    if (!s_trace && fmt && ( !strncmp(fmt, "fetch", 5) || !strncmp(fmt, "hotload:", 8) || !strncmp(fmt, "template header", 15)
         || !strncmp(fmt, "farfn", 5) || !strncmp(fmt, "scriptid:", 9) || !strncmp(fmt, "ready:", 6) || !strncmp(fmt, "readraw:", 8)
         || !strncmp(fmt, "waypoints:", 10) || !strncmp(fmt, "botcmd: INPUT", 13) || !strncmp(fmt, "botcmd: DISPATCH", 16) || !strncmp(fmt, "botcmd: op=", 11) ) )
        return;
    LogLockInit();
    char buf[640]; int n = 0;
    if (TryEnterCriticalSection(&g_logLock))
    {
        va_list ap; va_start(ap, fmt);
        n = _vsnprintf(buf, sizeof(buf) - 2, fmt, ap);
        va_end(ap);
        LeaveCriticalSection(&g_logLock);
        if (n < 0) n = 0; if (n > (int)sizeof(buf) - 2) n = sizeof(buf) - 2;
    }
    else
    {
        // busy (another thread is formatting, or we are on an exception/exit path): copy fmt raw - and
        // write it SYNCHRONOUSLY: the ring in LogRaw is single-writer (the formatting lock serialises its
        // callers); a second writer here raced g_logHead and corrupted the ring (map load died at fetch #285
        // with exit 0, session 2026-12-22 14:0x)
        while (n < (int)sizeof(buf) - 3 && fmt[n]) { buf[n] = fmt[n]; n++; }
        buf[n++] = '\r'; buf[n++] = '\n';
        LogRawSync(buf, n);
        g_progressTick = GetTickCount();
        return;
    }
    buf[n++] = '\r'; buf[n++] = '\n';
    LogRaw(buf, n);
    g_progressTick = GetTickCount();
    if (g_loadActive && n > 32 && strstr(buf, "Server started - map")) g_loadActive = 0;   // the map is up: hang watchdog off
}

// ---- iw5bw-port: placeholder-guard on the pair lookup body (0x4d9030) -------------------
// 0x4d9030 = the pair lookup __cdecl(table, id): returns the loaded function's address, or -
// for an unregistered pair - the address derived from the GLOBAL TEMPLATE record
// (g_templateHeader's zone). The deferred far-call resolver 0x4d6800 treats edx != 0 as
// "target loaded" and patches the far-call operand with THAT placeholder address; when the
// placeholder's buffer is gone the VM jumps into freed memory: the 0x4DECA6 /
// read @0x22B4xxxx ghost (bw34-bw55). Guard: when the result lands inside the template span,
// force edx = 0 (a miss) so 0x4d6800 takes the deferred-store path; the VM then resolves the
// call by name at execution time (works for loader-built targets - the mod's stock calls live
// in _bw_stock_local - and for stock targets whose canonical strings exist).
// Chain: 0x4d9030 (E9) -> DetourThunk (asm) -> Lookup90Wrap (C) -> Lookup90ViaTramp (asm)
//        -> g_90tramp (stolen bytes + jmp into 0x4d9030+9).
static unsigned char g_90tramp[16];      // 9 stolen bytes + E9 back into 0x4d9039
static unsigned g_90trampAddr = 0;       // the trampoline's address (for the asm call)
static unsigned g_90edx = 0;             // the body's edx ("loaded" flag), saved by the asm
static unsigned g_90hits = 0;

static void __declspec(naked) Lookup90ViaTramp(void)   // __cdecl(a1, a2) -> eax, edx in g_90edx
{
    __asm
    {
        pop ecx                          // our return address (into Lookup90Wrap); esp = &a1
        call dword ptr [g_90trampAddr]   // trampoline: ret=next-instr, a1 at +4, a2 at +8
        mov g_90edx, edx
        jmp ecx                          // tail-return; eax = the lookup result
    }
}

// __cdecl(a1, a2): calls the original via the trampoline, guards the result. edx is returned
// via g_90edx (the C caller reads it right after).
static unsigned g_90wrapRet = 0;
static void __cdecl Lookup90WrapCalc(unsigned a1, unsigned a2)
{
    static LONG n = 0;
    LONG me = InterlockedIncrement(&n);
    if (me < 12) Log("p90wrap[%d]: a1=%08X a2=%08X", me, a1, a2);
    unsigned r = ((unsigned (__cdecl*)(unsigned, unsigned))Lookup90ViaTramp)(a1, a2);
    unsigned lo = 0, hi = 0;
    if (g_templateHeader)
    {
        lo = g_templateHeader->data;
        hi = lo + g_templateHeader->len2 + g_templateHeader->fieldC + 64;
    }
    if (lo != 0 && r >= lo && r < hi)
    {
        // inside the template span -> the pair is unregistered: return the address of the
        // persistent bw_stub() function (an empty GSC body = returns undefined) so the far
        // call lands somewhere real and harmless instead of the ghost/fatal.
        if (g_stubFuncAddr) r = g_stubFuncAddr;
        else { g_90edx = 0; r = 0; }     // the stub is not built yet: force a miss
        g_90hits++;
    }
    g_90wrapRet = r;
}

unsigned StubFuncAddrGet(void); void StubFuncAddrSet(unsigned a);   // the defs at the bottom
static void __declspec(naked) Lookup90GuardC(void)     // __cdecl(a1, a2); jmp-target from fn
{
    __asm
    {
        mov ecx, dword ptr [esp + 4]     // arg1
        mov edx, dword ptr [esp + 8]     // arg2
        push edx
        push ecx
        call Lookup90WrapCalc            // cdecl(a1, a2)
        add esp, 8
        mov eax, g_90wrapRet
        mov edx, g_90edx                 // the caller reads edx = the loaded flag
        ret 8                            // cdecl cleanup
    }
}
static void SoftenDeferredImportFatalInner(void)
{
    BYTE* fn = (BYTE*)0x4D9030;           // 0x4D90A0 = a 12-byte tail-jump thunk into this body
    char b[80]; unsigned p = 0;
    for (int k = 0; k < 16 && p < sizeof(b) - 4; k++) p += (unsigned)_snprintf(b + p, sizeof(b) - p - 1, "%02X", fn[k]);
    b[p] = 0;
    Log("p90guard: 0x4D9030 prologue = %s", b);
    static const BYTE EXPECT[] = { 0x8B, 0x44, 0x24, 0x08, 0x8B, 0x4C, 0x24, 0x04, 0x56 };
    if (memcmp(fn, EXPECT, 9) != 0) { Log("p90guard: prologue mismatch - NOT hooked"); return; }
    memcpy(g_90tramp, fn, 9);
    g_90trampAddr = (unsigned)(ULONG_PTR)g_90tramp;
    g_90tramp[9] = 0xE9;
    *(LONG*)(g_90tramp + 10) = (LONG)((LONG_PTR)(fn + 9) - (LONG_PTR)(g_90tramp + 14));
    DWORD op; VirtualProtect(g_90tramp, sizeof(g_90tramp), PAGE_EXECUTE_READWRITE, &op);
    VirtualProtect(fn, 5, PAGE_EXECUTE_READWRITE, &op);
    // DISABLED (bw78-bw87): the chain works mechanically but the guard's forced-miss/redirect
    // changes the boot flow and the server still dies later (write @2 inside the stock zone).
    // The 0x4d9030 function = SL_GetString-varpool (NOT the pair lookup I assumed - see the
    // handoff). Keep this off until the real pair-lookup address is identified.
    if (GetEnvironmentVariableA("TEKNO_P90GUARD", NULL, 0) != 1) return;
    fn[0] = 0xE9;                                          // JMP the detour thunk
    *(LONG*)(fn + 1) = (LONG)((LONG_PTR)(void*)Lookup90GuardC - (LONG_PTR)(fn + 5));
    VirtualProtect(fn, 5, op, &op);
    Log("p90guard: 0x4D9030 hooked (placeholder pairs forced to miss)");
}


static void WriteJump(BYTE* at, void* target)
{
    DWORD old;
    VirtualProtect(at, 5, PAGE_EXECUTE_READWRITE, &old);
    LONG_PTR rel = (LONG_PTR)target - (LONG_PTR)(at + 5);
    at[0] = 0xE8;                      // keep the CALL: stack stays balanced
    *(LONG*)(at + 1) = (LONG)rel;
    VirtualProtect(at, 5, old, &old);
}

// ---- binary gate (hardening R1) ----------------------------------------------------------------------------
// The loader is hardwired to ONE engine build (iw5mp_server.exe 1.4.382, image base 0x400000, no
// relocation): absolute VAs, builtin-table slots, and struct offsets (client_t stride 0x78688,
// ps+0x274, ping +0x21478, sess +0x3338) that have NO runtime check anywhere. Call sites verify
// their bytes - struct offsets cannot. On any other build they corrupt silently. Gate everything:
// (1) in-memory image fingerprint (SizeOfImage + CRC32 over the mapped .text section),
// (2) expected bytes + E8 target at every detour site (dumped from the real binary, see
//     tools/dump_expect.py - never transcribed from comments).
// Tier (2) is absolute. Tier (1) can be overridden with TEKNO_ALLOW_UNVERIFIED=1 (diagnosis on a
// test server only). On any failure: marker file next to the exe, NOTHING installed, vanilla server.

static DWORD Crc32Update(DWORD crc, const BYTE* p, size_t n)
{
    static DWORD table[256]; static int tableInit = 0;
    if (!tableInit)
    {
        for (DWORD i = 0; i < 256; i++) { DWORD c = i; for (int k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1; table[i] = c; }
        tableInit = 1;
    }
    crc ^= 0xFFFFFFFFu;
    for (size_t i = 0; i < n; i++) crc = table[(crc ^ p[i]) & 0xFF] ^ (crc >> 8);
    return crc ^ 0xFFFFFFFFu;
}

// Expected bytes at every detour site, dumped from iw5mp_server.exe 1.4.382 (md5-verified install;
// regenerate with a PE dump if the gate ever fires on a legitimately identical build).
static const BYTE XP_FIND[]     = { 0xE8, 0x7D, 0x6F, 0xF7, 0xFF };   // 0x4DE8DE -> 0x455860
static const BYTE XP_READY[]    = { 0xE8, 0x53, 0x71, 0xF7, 0xFF };   // 0x4DE8E8 -> 0x455A40
static const BYTE XP_READRAW[]  = { 0xE8, 0xA0, 0xA0, 0xF7, 0xFF };   // 0x4DE92B -> 0x4589D0
static const BYTE XP_ENTRY[]    = { 0xE8, 0xE8, 0xC0, 0xFD, 0xFF };   // 0x49F613 -> 0x47B700
static const BYTE XP_BOTFRAME[] = { 0x56, 0x57, 0xE8, 0xE9, 0xC8, 0xFF, 0xFF }; // 0x4EC790, call 0x4E9080
static const BYTE XP_LOADSCRIPT[] = { 0x83, 0xEC, 0x08, 0x56, 0x68, 0x00, 0x08, 0x00, 0x00 }; // 0x4D7080
static const BYTE XP_CALCPINGS[]  = { 0x83, 0xEC, 0x40, 0x53, 0x33, 0xDB };   // 0x4EC1E0
static const BYTE XP_CHECKTIMEOUTS[] = { 0x83, 0xEC, 0x08, 0xA1, 0x60, 0xD9, 0x75, 0x05 }; // 0x4EC300
static const BYTE XP_CLIENTBEGIN[] = { 0x81, 0xEC, 0x04, 0x04, 0x00, 0x00, 0x53, 0x55, 0x56, 0x57 }; // 0x477CA0
static const BYTE XP_BOTUSERCMD[]  = { 0x83, 0xEC, 0x2C, 0x83, 0xBF, 0x24, 0x14, 0x02, 0x00, 0x00 }; // 0x4EC5F0
static const BYTE XP_EXECUSERCMD[] = { 0x53, 0x8B, 0x5C, 0x24, 0x0C };        // 0x4E7760
static const BYTE XP_MEMCPY[]      = { 0x55, 0x8B, 0xEC, 0x53, 0x56, 0x57, 0x8B, 0x5D, 0x0C }; // 0x5185C0
static const BYTE XP_FIXUP[]       = { 0x83, 0xEC, 0x08, 0x55, 0x8B, 0x6C, 0x24, 0x10 };   // 0x4D6950
static const BYTE XP_FARFN[]       = { 0x83, 0xEC, 0x18, 0x56, 0x8B, 0x74, 0x24, 0x20 };   // 0x4D6800

// Verify one site: exact bytes + (for E8 sites) the resolved call target. Returns 0 and logs on mismatch.
static int VerifySite(const char* name, DWORD va, const BYTE* expect, int len, DWORD callTarget)
{
    BYTE* p = (BYTE*)(ULONG_PTR)va;
    for (int i = 0; i < len; i++)
    {
        if (p[i] != expect[i]) { Log("binary: site %s @%08X byte %d is %02X, expected %02X", name, va, i, p[i], expect[i]); return 0; }
    }
    if (callTarget && p[0] == 0xE8)
    {
        BYTE* resolved = p + 5 + *(LONG*)(p + 1);
        if (resolved != (BYTE*)callTarget) { Log("binary: site %s @%08X calls %p, expected %08X", name, va, resolved, callTarget); return 0; }
    }
    return 1;
}

// Full gate. Returns 1 when every site + the image fingerprint match; 0 = install nothing.
static int BinaryGateVerify(void)
{
    BYTE* base = (BYTE*)GetModuleHandleA(NULL);
    if (base != (BYTE*)0x400000)
    {
        Log("binary: image base is %p, not 0x400000 (relocated build) - the loader cannot run", base);
        return 0;
    }
    // PE headers are mapped at base; SizeOfImage at optional header +0x38 (PE32)
    DWORD e_lfanew = *(DWORD*)(base + 0x3C);
    DWORD sizeOfImage = *(DWORD*)(base + e_lfanew + 4 + 20 + 56);
    if (sizeOfImage != 0x60A4000u)
    {
        Log("binary: SizeOfImage is %08X, expected 060A4000 (1.4.382)", sizeOfImage);
        return 0;
    }
    // .text CRC: INFORMATIONAL ONLY. Empirically the TeknoMW3 launcher patches bytes into the
    // image at every start (the mapped bytes at 0x401000 match the file, yet the .text CRC differs
    // between two consecutive runs: C3090F3F then 332AAEEA) - a whole-section CRC can never be a
    // stable fingerprint here. The enforcing tier is the per-site byte check below: those sites
    // were byte-stable across every build/run so far, and any other engine build changes code
    // layout widely enough that at least one site mismatch catches it.
    DWORD textCrc = 0xFFFFFFFFu;
    int textOk = 0;
    {
        DWORD textCrc = 0xFFFFFFFFu;
        int textOk = 0;
        DWORD sectOff = e_lfanew + 4 + 20 + *(WORD*)(base + e_lfanew + 4 + 16) /*SizeOfOptionalHeader*/;
        WORD nSect = *(WORD*)(base + e_lfanew + 4 + 2);
        __try
        {
            for (WORD s = 0; s < nSect; s++)
            {
                BYTE* sh = base + sectOff + (DWORD)s * 40;
                if (memcmp(sh, ".text", 5) != 0) continue;
                DWORD vsize = *(DWORD*)(sh + 8), va = *(DWORD*)(sh + 12);
                // mapped memory: read vsize bytes from base+va (raw tail maps as zeros; rsize >= vsize here,
                // so the bytes are the file's) - SEH guards the read
                BYTE* p = base + va;
                // per-byte CRC over vsize (2.9 MB - one-time at startup)
                {
                    static DWORD table[256]; static int init = 0;
                    if (!init) { for (DWORD i = 0; i < 256; i++) { DWORD c = i; for (int k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1; table[i] = c; } init = 1; }
                    DWORD c = 0xFFFFFFFFu;
                    for (DWORD i = 0; i < vsize; i++) c = table[(c ^ p[i]) & 0xFF] ^ (c >> 8);
                    textCrc = c ^ 0xFFFFFFFFu;
                }
                textOk = 1;
                break;
            }
        }
        __except (EXCEPTION_EXECUTE_HANDLER) { Log("binary: exception reading .text for CRC"); textOk = 0; }
    }
    if (textOk) Log("binary: .text CRC32 %08X (informational - the Tekno launcher patches the image per run)", textCrc);

    // tier 2: every detour site, absolute (the enforcing fingerprint)
    int ok = 1;
    ok &= VerifySite("DB_FindXAssetHeader", 0x4DE8DE, XP_FIND, sizeof(XP_FIND), 0x455860);
    ok &= VerifySite("DB_AssetLoading",    0x4DE8E8, XP_READY, sizeof(XP_READY), 0x455A40);
    ok &= VerifySite("DB_ReadRawFile",     0x4DE92B, XP_READRAW, sizeof(XP_READRAW), 0x4589D0);
    ok &= VerifySite("server frame init",  0x49F613, XP_ENTRY, sizeof(XP_ENTRY), 0x47B700);
    ok &= VerifySite("SV_BotFrame",        0x4EC790, XP_BOTFRAME, sizeof(XP_BOTFRAME), 0);
    ok &= VerifySite("Scr_LoadScript",     0x4D7080, XP_LOADSCRIPT, sizeof(XP_LOADSCRIPT), 0);
    ok &= VerifySite("SV_CalcPings",       0x4EC1E0, XP_CALCPINGS, sizeof(XP_CALCPINGS), 0);
    ok &= VerifySite("SV_CheckTimeouts",   0x4EC300, XP_CHECKTIMEOUTS, sizeof(XP_CHECKTIMEOUTS), 0);
    ok &= VerifySite("SV_ClientBegin",     0x477CA0, XP_CLIENTBEGIN, sizeof(XP_CLIENTBEGIN), 0);
    ok &= VerifySite("SV_BotUsercmd",      0x4EC5F0, XP_BOTUSERCMD, sizeof(XP_BOTUSERCMD), 0);
    ok &= VerifySite("SV_ExecUsercmd",     0x4E7760, XP_EXECUSERCMD, sizeof(XP_EXECUSERCMD), 0);
    ok &= VerifySite("Com_Memcpy",         0x5185C0, XP_MEMCPY, sizeof(XP_MEMCPY), 0);
    ok &= VerifySite("Scr_FixupFarCalls",  0x4D6950, XP_FIXUP, sizeof(XP_FIXUP), 0);
    ok &= VerifySite("SCR_FarFn",          0x4D6800, XP_FARFN, sizeof(XP_FARFN), 0);
    if (!ok)
    {
        Log("binary: hook sites do not match - NOTHING installed (vanilla server). Set TEKNO_ALLOW_UNVERIFIED=1 ONLY to diagnose on a different test build (struct offsets will be unverified).");
        char v[8]; DWORD nv = GetEnvironmentVariableA("TEKNO_ALLOW_UNVERIFIED", v, sizeof(v) - 1);
        if (nv > 0 && nv < sizeof(v) && v[0] == '1')
        {
            Log("binary: TEKNO_ALLOW_UNVERIFIED=1 - installing on a MISMATCHED build, at your own risk");
            return 1;
        }
        return 0;
    }
    // a marker from an earlier failed run must not linger once the gate passes
    {
        char exeDir[MAX_PATH]; GetModuleFileNameA(NULL, exeDir, MAX_PATH);
        char* slash = strrchr(exeDir, '\\'); if (slash) *slash = 0;
        char p[MAX_PATH]; _snprintf(p, sizeof(p) - 1, "%s\\gsc_binary_mismatch.txt", exeDir);
        DeleteFileA(p);
    }
    Log("binary: all %d hook sites verified (1.4.382)", 14);
    return 1;
}

static void BinaryGateWriteMarker(const char* reason)
{
    char exeDir[MAX_PATH]; GetModuleFileNameA(NULL, exeDir, MAX_PATH);
    char* slash = strrchr(exeDir, '\\'); if (slash) *slash = 0;
    char p[MAX_PATH]; _snprintf(p, sizeof(p) - 1, "%s\\gsc_binary_mismatch.txt", exeDir);
    HANDLE h = CreateFileA(p, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, 0, NULL);
    if (h != INVALID_HANDLE_VALUE) { DWORD w; WriteFile(h, reason, (DWORD)strlen(reason), &w, NULL); CloseHandle(h); }
}

static const char* SafeName(const char* s) { return s ? s : "(null)"; }

// The engine encodes far calls as (funcAddr - target) * 4 (FUN_004d6800), where funcAddr
// lives in the script hunk (~0x01F40000). Our code must sit in the same neighbourhood or the
// displacement overflows. Walk outward from the hunk until VirtualAlloc succeeds.
// Blocks are allocated in whole 64 KB units (VirtualAlloc reserves that much per call anyway): a script
// re-fetched on a later map gets its bytecode restored into the same block as long as it still fits.
static DWORD CodeCapFor(DWORD need) { DWORD cap = (need + 0xFFFF) & ~0xFFFFu; return cap < 0x10000 ? 0x10000 : cap; }
static BYTE* AllocCodeNear(void* nearAddr, SIZE_T size)
{
    SYSTEM_INFO si; GetSystemInfo(&si);
    SIZE_T gran = si.dwAllocationGranularity;
    BYTE* base = (BYTE*)(((ULONG_PTR)nearAddr) & ~(gran - 1));
    for (LONG step = 0; step < 4096; step++)
    {
        LONG sign = (step & 1) ? -1 : 1; LONG mag = (step + 1) / 2;   // upward first
        BYTE* hint = base + (LONG_PTR)(sign * mag * (LONG)gran);
        BYTE* p = (BYTE*)VirtualAlloc(hint, size, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
        if (p) return p;
    }
    return (BYTE*)VirtualAlloc(NULL, size, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
}

static BYTE* ReadWholeFile(HANDLE h, DWORD* outSize)
{
    DWORD size = GetFileSize(h, NULL);
    BYTE* buf = (BYTE*)HeapAlloc(g_heap, 0, size + 16);
    DWORD read = 0;
    if (!ReadFile(h, buf, size, &read, NULL) || read != size) { HeapFree(g_heap, 0, buf); return NULL; }
    memset(buf + size, 0, 16);
    *outSize = size;
    return buf;
}

static void LoadPreloadList(void)
{
    char path[MAX_PATH]; _snprintf(path, sizeof(path) - 1, "%s\\_preload.txt", g_root);
    HANDLE h = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return;
    char buf[2048]; DWORD rd = 0; ReadFile(h, buf, sizeof(buf) - 1, &rd, NULL); CloseHandle(h); buf[rd] = 0;
    char* ctx = NULL; char* line = strtok_s(buf, "\r\n", &ctx);
    while (line && g_preloadCount < 64)
    {
        while (*line == ' ' || *line == '\t') line++;
        if (*line && *line != '/' && *line != ';') strncpy(g_preloadList[g_preloadCount++], line, 95);
        line = strtok_s(NULL, "\r\n", &ctx);
    }
    Log("preload list: %d script(s)", g_preloadCount);
}

// ---- Hook 2: "still loading?" probe. For our brand-new assets answer "no" so the
// engine takes the streaming path (DB_ReadRawFile) instead of waiting forever. ----
static unsigned char __cdecl ReadyHook(int type, const char* name)
{
    EnterCriticalSection(&g_lock);
    int ours = (name != NULL && g_readyName[0] && strcmp(name, g_readyName) == 0 && g_readyIsNew);
    LeaveCriticalSection(&g_lock);
    if (type == 0x27 && ours) return 0;
    unsigned char r = g_origReady(type, name);
    // diagnostic (first probes of every map load): what the engine's own answer was for a name we did not claim
    if (type == 0x27 && g_readyDbg < 10 && g_mapLoads > 0) { g_readyDbg++; Log("ready: '%s' not ours (armed '%s') -> engine says %d", SafeName(name), g_readyName, r); }
    return r;
}


extern DWORD g_lastRawLen;   // defined in d3d9.c
// ---- Hook 1: asset lookup. ----
static char g_inflight[16][96]; static int g_inflightCount = 0;   // our scripts currently being loaded
static int Inflight(const char* n) { for (int i = 0; i < g_inflightCount; i++) if (!_stricmp(g_inflight[i], n)) return 1; return 0; }
// NEW assets we built, by name (the full entry and the map-rotation rules follow below): once a brand-new
// script is loaded, every later lookup of that name must hand back the same asset.
typedef struct BuiltEntry {
    char        name[96];
    SptHeader*  hdr;        // our header (process heap): len/len2/fieldC = our sizes, data = stock rawfile handle, dataEnd = code block
    BYTE*       code;       // RX block the engine executes from
    DWORD       codeCap;    // committed size of the block
    BYTE*       pristine;   // unpatched bytecode (as compiled), codeLen bytes
    DWORD       codeLen;
    BYTE*       stack;      // unpatched stack map, stackLen bytes (the pair as last served)
    DWORD       stackLen;
    LONG        loads;      // map loads that were served from this entry
    char*       sidecar;    // iw5bw-port: the .imports sidecar text (F/I records)
    int         bwLinked;   // this entry's imports were linked
} BuiltEntry;
// iw5bw-port: loader-side far-call linking (the .imports sidecar). The engine's deferred
// resolver misses pairs whose function records the stack parse skipped -> the placeholder
// ghost. We link our own inter-file calls: each built script keeps its sidecar text
// (F/I records from the xsk disassembly); BwLinkAll patches the live blocks lazily.
static void BwLinkAll(void);   // the impl below (defined after BuiltEntry/BuiltFind)

// iw5bw-port: the canonical-id -> name reverse map lives in canonlog.c; this wrapper resolves
// (scriptObj, nameId) to the built script's function address for the farfn ghost re-patch.
const char* CanonNameFor(int id);   // canonlog.c
unsigned BwFuncAddrForPub(int scriptObj, int nameId);

static BuiltEntry g_builtTab[32]; static int g_builtCount = 0;
static BuiltEntry* BuiltFind(const char* n) { for (int i = 0; i < g_builtCount; i++) if (!_stricmp(g_builtTab[i].name, n)) return &g_builtTab[i]; return NULL; }

// iw5bw-port: the funcAddr for a (script, func) pair from the built entries' sidecars
// (0 = unknown). Non-static: called from farlog.c's ghost re-patch.
static unsigned BwFuncAddrFor(const char* scriptName, const char* funcName)
{
    BuiltEntry* t = BuiltFind(scriptName);
    if (!t || !t->sidecar) return 0;
    const char* p = t->sidecar;
    while ((p = strstr(p, "\nF ")) != NULL)
    {
        p += 3;
        unsigned off = 0; char name[96];
        if (sscanf(p, "%u %95s", &off, name) == 2 && !_stricmp(name, funcName) && t->code)
            return (unsigned)(ULONG_PTR)(t->code + off);
        p = strchr(p, '\n');
        if (!p) break;
    }
    return 0;
}


// ---- iw5bw-port: loader-side far-call linking -------------------------------------------
// Sidecar format (written by HotWriteSidecar from the xsk disassembly):
//   F <byteOffset> <funcName>     the function's code offset in the .code blob (func0 = 1)
//   I <operandOffset> <scriptPath> <funcName>   a far-call operand site (the byte after the opcode)
static int BwFindFuncOffset(const char* sidecarText, const char* funcName)
{
    if (!sidecarText) return -1;
    const char* p = sidecarText;
    while ((p = strstr(p, "\nF ")) != NULL)
    {
        p += 3;
        unsigned off = 0; char name[96]; int k = 0;
        int n = sscanf(p, "%u %95s", &off, name);
        if (n == 2 && !_stricmp(name, funcName)) return (int)off;
        p = strchr(p, '\n');
        if (!p) break;
    }
    return -1;
}

// resolve + patch all the imports of one entry; returns the number still unresolved
static int BwLinkEntry(BuiltEntry* e)
{
    if (!e->sidecar || !e->code || e->bwLinked) return 0;
    int left = 0;
    const char* p = e->sidecar;
    while ((p = strstr(p, "\nI ")) != NULL)
    {
        p += 3;
        unsigned opOff = 0; char script[96]; char func[96];
        if (sscanf(p, "%u %95s %95s", &opOff, script, func) == 3)
        {
            BuiltEntry* t = BuiltFind(script);
            int fo = t ? BwFindFuncOffset(t->sidecar, func) : -1;
            if (t && fo >= 0 && t->code)
            {
                BYTE* operand = e->code + opOff;
                BYTE op = (opOff >= 1) ? operand[-1] : 0;
                if (op >= 0x28 && op <= 0x2E)
                {
                    unsigned funcAddr = (unsigned)(ULONG_PTR)(t->code + fo);
                    unsigned disp = (funcAddr - (unsigned)(ULONG_PTR)operand) * 4;
                    DWORD opv; VirtualProtect(operand, 3, PAGE_EXECUTE_READWRITE, &op);
                    operand[0] = disp & 0xFF; operand[1] = (disp >> 8) & 0xFF; operand[2] = (disp >> 16) & 0xFF;
                    VirtualProtect(operand, 3, op, &op);
                    static LONG logged = 0; if (InterlockedIncrement(&logged) <= 8)
                        Log("bwlink: %s +%u -> %s::%s @%08X (disp %08X)", e->name, opOff, script, func, funcAddr, disp);
                }
                else Log("bwlink: %s +%u opcode %02X unexpected - skipped", e->name, opOff, op);
            }
            else left++;
        }
        p = strchr(p, '\n');
        if (!p) break;
    }
    if (left == 0) e->bwLinked = 1;
    return left;
}

static void BwLinkAll(void)
{
    static LONG done = 0;
    if (InterlockedCompareExchange(&done, 1, 0) != 0) return;   // linked once - skip forever (perf)
    static LONG passes = 0;
    LONG pass = InterlockedIncrement(&passes);
    int totalLeft = 0;
    for (int i = 0; i < g_builtCount; i++)
    {
        int left = BwLinkEntry(&g_builtTab[i]);
        if (left > 0 && pass <= 3)
            Log("bwlink: pass %ld %s left=%d (unresolved imports)", pass, g_builtTab[i].name, left);
        totalLeft += left;
    }
    Log("bwlink: pass %ld totalLeft=%d", pass, totalLeft);
    if (totalLeft == 0) Log("bwlink: ALL LINKED");
}
static int g_rotFix = 1;   // read once from the environment in EarlyInstall (d3d9.c)
static void* BuiltLookup(const char* n) { for (int i = 0; i < g_builtCount; i++) if (!_stricmp(g_builtTab[i].name, n)) return g_builtTab[i].hdr; return NULL; }
static int g_builtDbg = 0;
// ---- map rotation (the second map load) -----------------------------------------------------------------
// The engine drops EVERY script at a map change: the script-table shutdown 0x4D70C0 (called at 0x49F61D, the
// last call of every map init FUN_0049F4D0) clears its script tables and the table init 0x4D7240 (first call
// of the next map init) resets the script hunk, so every script is fetched again BY NAME: DB_ReadRawFile
// streams len2+1 stack bytes into fresh temp memory (Hunk_AllocateTempMemoryHigh 0x5171B0) and the
// deserializer 0x4DE8D0 re-parses the bytecode, registering the exports and re-resolving every string slot
// and far call. A header we built on an earlier map is therefore only half the asset. Returning it bare (the
// loader before this fix, GSC_ROT_FIX=0) went wrong in this order, live on mp_dome -> mp_alpha (smoke
// rot-diag3/4):
//   fetch #290 maps/mp/_tekno_entry -> built-cache HIT, no stack parked, ReadyHook not armed
//   ready: 'maps/mp/_tekno_entry' not ours -> engine says 1      DB_AssetLoading 0x455A40: no pool entry for a
//                                                               brand-new name = "still loading"
//   -> the deserializer returns at 0x4DE8F2 without reading anything: an EMPTY script is registered, its
//      required scripts (maps/mp/bots, 240 KB of them) are never fetched, the parent's deferred far call
//      cannot be resolved ("fixup: skipped (no code base)")
//   fetch #291 879 (maps/mp/gametypes/_menus, now the 7th fetch of the load instead of the 222nd)
//   -> HANG: the game thread spins in DB_FindXAssetHeader's wait-for-pending-asset path
//      (rets 004D4CDB Sleep(0) <- 004551A5 DB_LockXAssetInfo 0x455160 <- 00455939 in 0x455860), the fastfile
//      loader thread in the same spin; never returns (the harness then sees "EXITED early" or no log growth).
//   A same-map reload (no fastfile change) survives the empty script - which is why only a rotation showed it.
// Also the engine patches operands IN PLACE (string ids at 0x4DEA20 / 0x4DEB0B / 0x4DEB5D, far-call
// displacements at 0x4D6884): an inline function-name marker (0xFFFF) becomes an id <= 0x826A, which a
// re-parse takes for a slot and so skips the name in the stack -> the stack cursor desynchronises. A re-fetch
// must therefore: restore the pristine bytecode into the SAME block (every far call fixed up for the new map
// resolves to the block the new map parses), park the stack again, arm ReadyHook.
// GSC_ROT_FIX=0 in the environment restores the old behaviour (returns the bare header) for diagnosis.

// ---- hang watchdog ---------------------------------------------------------------------------------------
// A map load that stops making progress (no fetch, no raw read, no console line for 10 s) is a hang in
// the engine's loader: snapshot EIP + the code addresses on the stack of every thread of this process.
// Threads are suspended one at a time for GetThreadContext only; the lines are formatted afterwards.
static volatile DWORD g_gameTid = 0; static int g_hangDumps = 0;
static const char* ModuleOf(ULONG_PTR addr, unsigned* off)
{
    static char mod[MAX_PATH]; HMODULE hm = NULL;
    *off = 0;
    if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCSTR)addr, &hm) && hm)
    { GetModuleFileNameA(hm, mod, MAX_PATH); mod[MAX_PATH - 1] = 0; char* b = strrchr(mod, '\\'); *off = (unsigned)(addr - (ULONG_PTR)hm); return b ? b + 1 : mod; }
    return "?";
}
static DWORD WINAPI HangWatchThread(LPVOID p)
{
    (void)p; Sleep(30000);   // let the process come up
    for (;;)
    {
        Sleep(1000);
        if (!g_loadActive) continue;
        DWORD idle = GetTickCount() - g_progressTick;
        if (idle < 10000 || g_hangDumps >= 3) continue;
        g_hangDumps++;
        char lines[128][192]; int nl = 0; int this = GetCurrentThreadId(); DWORD pid = GetCurrentProcessId();
        HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
        if (snap != INVALID_HANDLE_VALUE)
        {
            THREADENTRY32 te; memset(&te, 0, sizeof(te)); te.dwSize = sizeof(te);
            for (BOOL ok = Thread32First(snap, &te); ok && nl < 100; ok = Thread32Next(snap, &te))
            {
                if (te.th32OwnerProcessID != pid || te.th32ThreadID == (DWORD)this) continue;
                HANDLE h = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT, FALSE, te.th32ThreadID);
                if (!h) continue;
                BOOL got = FALSE; CONTEXT c; memset(&c, 0, sizeof(c)); c.ContextFlags = CONTEXT_CONTROL | CONTEXT_INTEGER;
                DWORD rets[28]; int found = 0;   // innermost 28 code addresses on the stack (the first ones are the live frames)
                if (SuspendThread(h) != (DWORD)-1)
                {
                    // only GetThreadContext + ReadProcessMemory (syscalls, no loader/heap lock) while the thread is held
                    if (GetThreadContext(h, &c))
                    {
                        got = TRUE;
                        // code addresses on the stack, innermost first (engine 0x401000-0x7C0000, TeknoMW3S 0x10000000+, our dll 0x68000000+)
                        for (DWORD i = 0; i < 640 && found < 28; i++)
                        {
                            DWORD v; if (!ReadProcessMemory(GetCurrentProcess(), (LPCVOID)(c.Esp + i * 4), &v, 4, NULL)) break;
                            if ((v >= 0x00401000 && v < 0x007C0000) || (v >= 0x10001000 && v < 0x10800000) || (v >= 0x68001000 && v < 0x68100000)) rets[found++] = v;
                        }
                    }
                    ResumeThread(h);
                }
                if (got && nl < 100)
                {
                    unsigned off; const char* m = ModuleOf(c.Eip, &off);   // after the resume: takes the loader lock
                    int n = _snprintf(lines[nl], 192, "tid %5lu eip=%08X (%s+0x%X) esp=%08X ebp=%08X rets:", te.th32ThreadID, c.Eip, m, off, c.Esp, c.Ebp);
                    int k0 = 0;   // 12 addresses per line, continuation lines for the rest
                    while (k0 < found)
                    {
                        int k = k0;
                        for (; k < found && k - k0 < 12; k++) n += _snprintf(lines[nl] + n, 192 - n - 1, " %08X", rets[k]);
                        nl++; k0 = k;
                        if (k0 < found) n = _snprintf(lines[nl], 192, "HANG-cont:");
                    }
                }
                CloseHandle(h);
            }
            CloseHandle(snap);
        }
        Log("HANG: map load #%ld: no progress for %lu ms (fetches %ld, built %d, ready='%s' isnew=%ld, pending stack %p/%lu) - %d thread snapshot(s)",
            g_mapLoads, idle, g_hits, g_builtCount, g_readyName, g_readyIsNew, g_pendingStack, g_pendingStackLen, nl);
        for (int i = 0; i < nl; i++) Log("HANG: %s", lines[i]);
        g_progressTick = GetTickCount();
    }
    return 0;
}

// TeknoGSC hot-compile: compile custom_scripts\<name>.gsc in memory and cache <name> + .code.
// Returns 1 when the pair now exists on disk (caller re-reads it the normal way).
typedef int (*HotCompileFn)(const char*, const char*, int, unsigned char**, unsigned long*, unsigned char**, unsigned long*, char*, int);
// the C++ side (hotload.cpp) exports HotCompile; the C side links it directly (see d3d9.c)
extern int HotCompile(const char*, const char*, int, unsigned char**, unsigned long*, unsigned char**, unsigned long*, char*, int);
extern int HotTokenName(unsigned long id, char* out, int outLen);   // stock script token id -> engine path
// hardening R4: content digest of the source + its include closure (custom .gsc recursed; stock
// .gscbin by size+mtime; salted with the compiler identity). 0 = could not compute (compile anyway).
extern int HotSourceHash(const char* gscPath, const char* workdir, unsigned long long* outHash);
extern int HotWriteSidecar(const char* sidecarPath, const unsigned char* code, unsigned long codeLen, const unsigned char* stack, unsigned long stackLen);
static HotCompileFn g_hotCompile = NULL;
static char g_stockDir[MAX_PATH] = "";
static char g_cacheDir[MAX_PATH] = "";      // <custom_scripts>\.cache  (compiled pairs live here; scratch output, rewritten on every map load)

// full path of the cached pair for an engine name: <custom_scripts>\.cache\maps\mp\...(+".code")
static int CachePathFor(const char* engineName, const char* ext, char* out, int outLen)
{
    char rel[MAX_PATH]; _snprintf(rel, sizeof(rel) - 1, "%s", engineName);
    for (char* p = rel; *p; ++p) if (*p == '/') *p = '\\';
    int n = _snprintf(out, outLen - 1, "%s\\%s%s", g_cacheDir, rel, ext);
    // make sure the directory exists (create every level under .cache)
    char tmp[MAX_PATH]; strncpy(tmp, out, sizeof(tmp) - 1); tmp[sizeof(tmp) - 1] = 0;
    for (char* q = tmp + strlen(g_cacheDir) + 1; *q; ++q) if (*q == '\\') { *q = 0; CreateDirectoryA(tmp, NULL); *q = '\\'; }
    return (n > 0 && n < outLen - 1);
}

static int g_idResolvedDbg = 0;

// Diagnostic (gsc_slotdump 1 in admin\Server.cfg): ask the engine for the stock header of every
// gametype script and print the real stack/code slot sizes. Read-only: the engine's own lookup is
// called with the canonical string, nothing is patched. Needed because a gametype's slot is only
// visible to the loader when the engine actually loads that gametype.
static const char* const kGametypes[] = { "dm","war","tdm","dom","sd","sab","ctf","ctfpro","oneflag","dd","conf","grnd","gtnw","gun","infect","jugg","tjugg","koth","oic","tdef","vip","arena" };
static void SlotDump(int enabled)
{
    if (!enabled || !g_orig) return;
    ConPrint("[GSC] stock slots (stack bytes / code bytes) - an override must not exceed these:\n");
    {   // the map script: the engine loads it by name, so it can be overridden - if it fits
        char mapname[64]; int mi = 0;
        // current map from the dvar-free source we have: the engine fetched maps/mp/<map> last; read it from the last parked name is unreliable, so ask by the known live one
        const char* maps[] = { "mp_dome", "mp_alpha", "mp_bootleg", "mp_carbon", "mp_hardhat", "mp_interchange", "mp_lambeth", "mp_mogadishu", "mp_overwatch", "mp_paris", "mp_park", "mp_seatown", "mp_underground", "mp_village", "mp_aground_ss", "mp_boardwalk", "mp_bravo", "mp_burn_ss", "mp_cement", "mp_courtyard_ss", "mp_crosswalk_ss", "mp_exchange", "mp_hillside_ss", "mp_italy", "mp_meteora", "mp_moab", "mp_morningwood", "mp_nola", "mp_plaza2", "mp_qadeem", "mp_radar", "mp_restrepo_ss", "mp_roughneck", "mp_shipbreaker", "mp_six_ss", "mp_terminal_cls" };
        SptHeader* any = NULL;
        for (int k = 0; k < 36 && !any; k++) { char pp[96]; _snprintf(pp, sizeof(pp) - 1, "maps/mp/%s", maps[k]); any = (SptHeader*)g_orig(0x27, (int)(ULONG_PTR)pp, 0); if (any && any->len2) { ConPrint("  [map]    %-18s stack %6u   code %6u\n", maps[k], any->len2 + 1, any->fieldC + 1); } else any = NULL; }
    }
    for (int i = 0; i < (int)(sizeof(kGametypes) / sizeof(kGametypes[0])); i++)
    {
        char path[96]; _snprintf(path, sizeof(path) - 1, "maps/mp/gametypes/%s", kGametypes[i]);
        SptHeader* h = (SptHeader*)g_orig(0x27, (int)(ULONG_PTR)path, 0);
        if (!h || h->len2 == 0) { ConPrint("  %-8s (not loaded on this map/server)\n", kGametypes[i]); continue; }
        ConPrint("  %-8s stack %6u   code %6u\n", kGametypes[i], h->len2 + 1, h->fieldC + 1);
    }
}
// Compile <custom_scripts>\<name>.gsc fresh on every map load. Not called when a pair sits next
// to the source: such a pair is either hand-built with pack_gsc.py (stock overrides) or
// deliberately shipped, and the loader never overwrites it.
// Returns 1 when a fresh pair is in the cache.
// ---- virtual script maps/mp/bots_wp_cur: one far call into the waypoint file of the RUNNING map ------------
// Why: the engine fixes up every far call of a script when that script loads, and the loader fetches
// each target -> a dispatcher with 36 far calls builds all 36 wps files at map start (8338 spawnstructs
// -> "exceeded maximum number of child1 script variables" / MT_AllocIndex failure, smoke p6/p7). With
// 12 or 24 present it works, so the pool simply cannot hold all 36. bots.gsc therefore far-calls only
// maps\mp\bots_wp_cur::load(); the loader writes that script for the current map (mapname dvar) and the
// engine then fixes up exactly ONE far call. Table = tools/import_waypoints.py's map -> file mapping.
static const char* g_wpTable[][2] = {
    {"mp_aground_ss","wps_aground"},{"mp_alpha","wps_lockdown"},{"mp_boardwalk","wps_boardwalk"},
    {"mp_bootleg","wps_bootleg"},{"mp_bravo","wps_mission"},{"mp_burn_ss","wps_uturn"},
    {"mp_carbon","wps_carbon"},{"mp_cement","wps_foundation"},{"mp_courtyard_ss","wps_erosion"},
    {"mp_crosswalk_ss","wps_intersection"},{"mp_dome","wps_dome"},{"mp_exchange","wps_downturn"},
    {"mp_hardhat","wps_hardhat"},{"mp_hillside_ss","wps_getaway"},{"mp_interchange","wps_interchange"},
    {"mp_italy","wps_piazza"},{"mp_lambeth","wps_fallen"},{"mp_meteora","wps_sanctuary"},
    {"mp_moab","wps_gulch"},{"mp_mogadishu","wps_bakaara"},{"mp_morningwood","wps_blackbox"},
    {"mp_nola","wps_parish"},{"mp_overwatch","wps_overwatch"},{"mp_park","wps_liberation"},
    {"mp_paris","wps_resistance"},{"mp_plaza2","wps_arkaden"},{"mp_qadeem","wps_oasis"},
    {"mp_radar","wps_outpost"},{"mp_restrepo_ss","wps_lookout"},{"mp_roughneck","wps_offshore"},
    {"mp_seatown","wps_seatown"},{"mp_shipbreaker","wps_decommission"},{"mp_six_ss","wps_vortex"},
    {"mp_terminal_cls","wps_terminal"},{"mp_underground","wps_underground"},{"mp_village","wps_village"}
};
static void* DvarFindVarHookCore(const char* name)
{
    void* dvar;
    __asm
    {
        mov   edi, name
        mov   eax, 0x51D290
        call  eax
        mov   dvar, eax
    }
    return dvar;
}
// returns 1 when the source was (re)written
static int WriteWaypointSelector(void)
{
    typedef const char* (__cdecl* DvarGetStringFn)(const char* name);
    // The map name, two sources, both accepted ONLY when they name a map of the table (garbage-proof):
    //   1. the "mapname" dvar_t read directly (rizin: Dvar_FindVar 0x51D290, +0x08 type byte, +0xC current
    //      char* for a string dvar; the type byte of a string dvar is 7 - Dvar_RegisterString 0x51E210
    //      pushes 7 into 0x51DEC0 - NOT 0, which is a bool: the earlier "== 0" test could never pass and
    //      the dvar source was silently dead, smoke p8..p14 always logged dvar=''). The engine itself
    //      reads this dvar for the map script (0x49F473..0x49F48C: Dvar_RegisterString -> [dvar+0xC]), so
    //      on every map after the first it already names the NEW map when our scripts load.
    //   2. g_curMap: the last maps/mp/<name> script the engine fetched (HookFindAsset) that is a known map.
    //      The map script is fetched AFTER our scripts (0x49F60e, after the gametype chain), so on a map
    //      change this is still the PREVIOUS map when the selector is compiled: it is only the first map's
    //      fallback, never allowed to override a valid dvar.
    const char* map = NULL; const char* file = NULL;
    __try
    {
        BYTE* dv = (BYTE*)DvarFindVarHookCore("mapname");
        const char* p = (dv && dv[8] == 7) ? *(const char**)(dv + 0x0C) : NULL;
        // diagnostic: what the dvar read really saw (pointer, type byte, string)
        Log("waypoints: dvar ptr=%p type=%d str='%s'", dv, dv ? dv[8] : -1, (p && (ULONG_PTR)p > 0x10000 && isalnum((unsigned char)p[0])) ? p : "");
        if (p && (ULONG_PTR)p > 0x10000 && isalnum((unsigned char)p[0]) && !strchr(p, '$') && strlen(p) < 40) map = p;
    }
    __except (EXCEPTION_EXECUTE_HANDLER) { map = NULL; }
    //   3. the playlist: main\default.dspl's first entry "<map>,<ruleset>,<weight>" is the map the server
    //      loads first (the engine reads it itself); the only early source on the very first map, before the
    //      dvar is set and before the map script is fetched.
    char plMap[64] = "";
    {
        char exeDir[MAX_PATH]; GetModuleFileNameA(NULL, exeDir, MAX_PATH); exeDir[MAX_PATH - 1] = 0;
        char* slash = strrchr(exeDir, '\\'); if (slash) *slash = 0;
        char pl[MAX_PATH]; _snprintf(pl, sizeof(pl) - 1, "%s\\main\\default.dspl", exeDir);
        HANDLE hp = CreateFileA(pl, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
        if (hp != INVALID_HANDLE_VALUE)
        {
            char b[512]; DWORD n = 0; ReadFile(hp, b, sizeof(b) - 1, &n, NULL); CloseHandle(hp); b[n] = 0;
            char* q = b; while (*q == ' ' || *q == '\t' || *q == '\r' || *q == '\n') q++;
            size_t k = 0; while (q[k] && q[k] != ',' && q[k] != '\r' && q[k] != '\n' && k < 40) k++;
            if (k > 0 && q[0] == 'm') { memcpy(plMap, q, k); plMap[k] = 0; }
        }
    }
    Log("waypoints: sources dvar='%s' curMap='%s' playlist='%s' (map load #%ld)", map ? map : "", g_curMap, plMap, g_mapLoads);
    for (int pass = 0; pass < 3 && !file; pass++)
    {
        const char* cand = pass == 0 ? map : (pass == 1 ? g_curMap : plMap);
        if (!cand || !*cand) continue;
        for (int i = 0; i < (int)(sizeof(g_wpTable) / sizeof(g_wpTable[0])); i++) if (!_stricmp(cand, g_wpTable[i][0])) { file = g_wpTable[i][1]; map = g_wpTable[i][0]; break; }
    }
    if (!file && map && *map && isalnum((unsigned char)map[0]) && !strchr(map, '$') && strlen(map) < 40) { /* a map without a waypoint file: only when it looks like a name */ }
    else if (!file) return 0;   // nothing trustworthy yet: keep the previous selector
    char want[512];
    if (file) _snprintf(want, sizeof(want) - 1, "// generated by the TeknoGSC loader for map %s - do not edit\r\nload()\r\n{\r\n\tmaps\\mp\\%s\\%s::load_waypoints();\r\n}\r\n", map, map, file);
    else       _snprintf(want, sizeof(want) - 1, "// generated by the TeknoGSC loader for map %s (no waypoint file) - do not edit\r\nload()\r\n{\r\n\tlevel.waypoints = [];\r\n}\r\n", map);
    char path[MAX_PATH]; _snprintf(path, sizeof(path) - 1, "%s\\maps\\mp\\bots_wp_cur.gsc", g_root);
    char have[512]; int n = 0; HANDLE hr = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (hr != INVALID_HANDLE_VALUE) { DWORD rd = 0; ReadFile(hr, have, sizeof(have) - 1, &rd, NULL); have[rd] = 0; CloseHandle(hr); n = _stricmp(have, want); }
    if (hr != INVALID_HANDLE_VALUE && n == 0) return 0;   // up to date
    { char d[MAX_PATH]; _snprintf(d, sizeof(d) - 1, "%s\\maps\\mp", g_root); CreateDirectoryA(d, NULL); }
    HANDLE hw = CreateFileA(path, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (hw == INVALID_HANDLE_VALUE) return 0;
    DWORD wr = 0; WriteFile(hw, want, (DWORD)strlen(want), &wr, NULL); CloseHandle(hw);
    Log("waypoints: selector written for map %s -> %s", map, file ? file : "(none)");
    return 1;
}
static int TryHotCompile(const char* path, const char* engineName)
{
    if (!g_hotCompile) return 0;
    if (engineName && !_stricmp(engineName, "maps/mp/bots_wp_cur"))
    {
        // the selector source is regenerated for the running map right before the compile below
        WriteWaypointSelector();
    }
    char gscPath[MAX_PATH]; _snprintf(gscPath, sizeof(gscPath) - 1, "%s.gsc", path);
    HANDLE hg = CreateFileA(gscPath, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (hg == INVALID_HANDLE_VALUE)
    {
        // no source: drop any stale cached pair (+ digest sidecar) so a DELETED script cannot keep
        // serving its old bytecode (a deleted custom gametype kept overriding the stock script from the cache).
        char sp[MAX_PATH], cp[MAX_PATH], hp[MAX_PATH];
        if (CachePathFor(engineName, "", sp, sizeof(sp))) DeleteFileA(sp);
        if (CachePathFor(engineName, ".code", cp, sizeof(cp))) DeleteFileA(cp);
        if (CachePathFor(engineName, ".hash", hp, sizeof(hp))) DeleteFileA(hp);
        return 0;   // no source: nothing to compile
    }
    CloseHandle(hg);
    Log("hotload: %s has a source", engineName);

    char stackPath[MAX_PATH], codePath[MAX_PATH];
    if (!CachePathFor(engineName, "", stackPath, sizeof(stackPath)) || !CachePathFor(engineName, ".code", codePath, sizeof(codePath))) return 0;

    // ---- hardening R4: hash-gated compile cache ------------------------------------------
// The old behaviour recompiled every source on every map load ("no cache, nothing stale") - correct
// but slow: a full bot tree recompiles synchronously ON THE GAME THREAD, stalling map load. A
// content digest of the source + its include closure is equally stale-proof: an edited file (or
// included file, or a rewritten bots_wp_cur selector) changes the digest; nothing else can change
// the bytecode (the compiler identity is salted in; kill switch GSC_COMPILE_CACHE=0).
    unsigned long long digest = 0; int haveDigest = 0;
    static int cacheOn = -1;
    if (cacheOn < 0) { char v[8]; DWORD nv = GetEnvironmentVariableA("GSC_COMPILE_CACHE", v, sizeof(v) - 1); cacheOn = !(nv > 0 && nv < sizeof(v) && v[0] == '0'); }
    char hashPath[MAX_PATH]; int haveHashPath = CachePathFor(engineName, ".hash", hashPath, sizeof(hashPath));
    if (cacheOn && haveDigest == 0 && HotSourceHash(gscPath, g_stockDir[0] ? g_stockDir : ".", &digest) == 1) haveDigest = 1;
    if (cacheOn && haveDigest && haveHashPath)
    {
        char stored[32] = ""; DWORD rd = 0;
        HANDLE hh = CreateFileA(hashPath, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
        if (hh != INVALID_HANDLE_VALUE) { ReadFile(hh, stored, sizeof(stored) - 1, &rd, NULL); CloseHandle(hh); stored[rd < sizeof(stored) ? rd : sizeof(stored) - 1] = 0; }
        char want[32]; _snprintf(want, sizeof(want) - 1, "%016llx", digest);
        // the sidecar also stores the pair sizes - a truncated pair must not be served as a hit
        int sizesOk = 0;
        {
            HANDLE hs = CreateFileA(stackPath, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
            HANDLE hc = CreateFileA(codePath, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
            if (hs != INVALID_HANDLE_VALUE && hc != INVALID_HANDLE_VALUE)
            {
                DWORD ss = GetFileSize(hs, NULL), cs = GetFileSize(hc, NULL); CloseHandle(hs); CloseHandle(hc);
                // stored format: "<digest16> <stackLen> <codeLen>"
                unsigned long long sd = 0; unsigned long slen = 0, clen = 0;
                if (sscanf(stored, "%llx %lu %lu", &sd, &slen, &clen) == 3 && sd == digest && slen == ss && clen == cs) sizesOk = 1;
            }
            else { if (hs != INVALID_HANDLE_VALUE) CloseHandle(hs); if (hc != INVALID_HANDLE_VALUE) CloseHandle(hc); }
        }
        if (sizesOk)
        {
            Log("hotcache: HIT %s (digest %s) - compile skipped", engineName, want);
            // iw5bw-port: ensure the link sidecar exists (a pair compiled by an older build has none)
            {
                char sc[MAX_PATH];
                if (CachePathFor(engineName, ".imports", sc, sizeof(sc)) && GetFileAttributesA(sc) == INVALID_FILE_ATTRIBUTES)
                {
                    char sp[MAX_PATH], cp[MAX_PATH];
                    if (CachePathFor(engineName, "", sp, sizeof(sp)) && CachePathFor(engineName, ".code", cp, sizeof(cp)))
                    {
                        HANDLE hs = CreateFileA(sp, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
                        HANDLE hc = CreateFileA(cp, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
                        if (hs != INVALID_HANDLE_VALUE && hc != INVALID_HANDLE_VALUE)
                        {
                            DWORD ss = GetFileSize(hs, NULL), cs = GetFileSize(hc, NULL);
                            BYTE* sb = (BYTE*)HeapAlloc(GetProcessHeap(), 0, ss + 1);
                            BYTE* cb = (BYTE*)HeapAlloc(GetProcessHeap(), 0, cs + 1);
                            DWORD r1 = 0, r2 = 0;
                            ReadFile(hs, sb, ss, &r1, NULL); ReadFile(hc, cb, cs, &r2, NULL);
                            CloseHandle(hs); CloseHandle(hc);
                            int n = HotWriteSidecar(sc, cb, cs, sb, ss);
                            HeapFree(GetProcessHeap(), 0, sb); HeapFree(GetProcessHeap(), 0, cb);
                            { extern unsigned HotDisasmFaults(void); Log("bwlink: sidecar %s written (hash-hit, %d imports, faults %u)", sc, n, HotDisasmFaults()); }
                        }
                        else { if (hs != INVALID_HANDLE_VALUE) CloseHandle(hs); if (hc != INVALID_HANDLE_VALUE) CloseHandle(hc); }
                    }
                }
            }
            return 1;
        }
        if (stored[0]) Log("hotcache: CHANGED %s (stored %s, now %s) - recompiling", engineName, stored, want);
    }

    DWORD compileStart = GetTickCount();
    // compile; the pair in .cache is replaced on success
    unsigned char *stk = NULL, *code = NULL; unsigned long stkLen = 0, codeLen = 0; char err[512];
    Log("hotload: compiling %s begin", engineName);
    if (!g_hotCompile(gscPath, g_stockDir[0] ? g_stockDir : ".", 0, &stk, &stkLen, &code, &codeLen, err, sizeof(err)))
    {
        Log("hotload: %s: compile error: %s", engineName, err);
        ConPrint("[GSC] ERROR in %s.gsc: %s\n", engineName, err);
        if (stk) HeapFree(g_heap, 0, stk); if (code) HeapFree(g_heap, 0, code);
        return 0;
    }

    int ok = 0;
    HANDLE hw = CreateFileA(stackPath, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, 0, NULL);
    if (hw != INVALID_HANDLE_VALUE)
    {
        DWORD w = 0; WriteFile(hw, stk, stkLen, &w, NULL); CloseHandle(hw);
        hw = CreateFileA(codePath, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, 0, NULL);
        if (hw != INVALID_HANDLE_VALUE) { WriteFile(hw, code, codeLen, &w, NULL); CloseHandle(hw); ok = 1; }
    }
    // iw5bw-port: the far-call link sidecar (the functions + the import sites from the
    // disassembly). MUST run before the buffers are freed below.
    {
        char sc[MAX_PATH];
        if (CachePathFor(engineName, ".imports", sc, sizeof(sc)))
        {
            int n = HotWriteSidecar(sc, code, codeLen, stk, stkLen);
            { extern unsigned HotDisasmFaults(void); Log("bwlink: sidecar %s written (%d imports, faults %u)", sc, n, HotDisasmFaults()); }
        }
    }
    HeapFree(g_heap, 0, stk); HeapFree(g_heap, 0, code);
    if (ok && cacheOn && haveDigest && haveHashPath)
    {
        // digest + pair sizes: the hit check validates the pair against what THIS digest produced
        char line[64]; int ln = _snprintf(line, sizeof(line) - 1, "%016llx %lu %lu", digest, stkLen, codeLen);
        HANDLE hh = CreateFileA(hashPath, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, 0, NULL);
        if (hh != INVALID_HANDLE_VALUE) { DWORD w = 0; WriteFile(hh, line, ln, &w, NULL); CloseHandle(hh); }
        else Log("hotcache: %s: could not write the digest sidecar (next map recompiles)", engineName);
    }
    Log("hotcache: compiled %s (stack %lu code %lu) in %lu ms", engineName, stkLen, codeLen, GetTickCount() - compileStart);
    ConPrint("[GSC] compiled %s.gsc -> %lu bytes bytecode\n", engineName, codeLen);
    return ok;
}

// Is [ptr, ptr+len) committed? The header we hand the engine carries the rawfile pointer of the stock asset
// that lent us its fastfile handle; the engine's DB_ReadRawFile inflates that many bytes from it (we overwrite
// the destination). The pointer lives in the fastfile zone buffer of the map it was taken on - normally kept
// loaded across maps, but a zone that moved would turn the inflate into an access violation inside zlib.
static int IsReadable(LPCVOID ptr, DWORD len)
{
    if (!ptr || !len) return 0;
    ULONG_PTR a = (ULONG_PTR)ptr, end = a + len;
    while (a < end)
    {
        MEMORY_BASIC_INFORMATION mbi; memset(&mbi, 0, sizeof(mbi));
        if (!VirtualQuery((LPCVOID)a, &mbi, sizeof(mbi)) || mbi.State != MEM_COMMIT || (mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD))) return 0;
        a = (ULONG_PTR)mbi.BaseAddress + mbi.RegionSize;
    }
    return 1;
}
static BYTE* HeapDup(LPCVOID src, DWORD len)
{
    if (!src || !len) return NULL;
    BYTE* d = (BYTE*)HeapAlloc(g_heap, 0, len);
    if (d) memcpy(d, src, len);
    return d;
}

// ---- CHILD1 MEMORY EXPANSION (the 17-bots-forever fix) ----
// rizin take-path protocol (0x4D89B0..0x4D8A84): the child1 allocator pops the
// SECTION-RELATIVE doubly-linked free chain (head = entry51200+2, tail = entry51200+0,
// links = index-1/index+1, marker byte+6 = 0x18); "exceeded child1" fires ONLY when
// the chain is empty and the hint block has no free slot. There is NO numeric cap
// check - the capacity IS the chain. So: VirtualAlloc a block right after the MT array
// (entries address linearly as base + 51200*16 + rel*16), initialize the new entries
// and APPEND them to the chain. +131064 entries (~+128%) to child1, no engine patches.
// The old child0 section is left alone (it oscillates fine). TEKNO_NO_EXPAND=1 disables.
static LONG g_poolExpanded = 0;

static void VarPoolExpandChild1(void)
{
	if (InterlockedCompareExchange(&g_poolExpanded, 1, 0) != 0) return;
	BYTE* base = (BYTE*)(ULONG_PTR)0x1D87B00;
	BYTE* hdr = base + (ULONG_PTR)51200 * 16;   // child1 section header entry
	DWORD tail = *(WORD*)(hdr + 0);             // section-relative
	if (*(WORD*)(hdr + 2) == 0) { Log("varpool: child1 chain empty at boot - expansion skipped"); return; }
	// entries address linearly: base + (51200 + rel) * 16. The old table ends at
    // base + 153600*16 = 0x1FDFB00; entries rel 102400..102543 would overlap the image's
    // last partial page globals - the chain starts past them, at the next page boundary.
	BYTE* page = (BYTE*)(ULONG_PTR)0x1FE0000;
	DWORD relFirst = 102544;
	DWORD count = 131072 - 8;                   // 8 tail entries stay unchained (zero-filled,
	                                            //  byte6=0 = "busy" for the hint block scan)
	// NO VirtualAlloc: the PE .data section virtual size is 0x5D015BC (~97MB) - the region
	// past the MT array is already committed, zero-filled BSS. A python scan of the whole
	// .text found no static references into [0x1FE0000, 0x2300000) (the only hits were
	// misaligned instruction fragments / call displacements / constant masks), so nothing
	// in the engine ever uses this range - it is ours.
	__try
	{
		// ALL child1 bookkeeping is SECTION-RELATIVE (the init loop counts 0..102399 for the
		// second section; take computes the address as (rel + 51200) * 16 + base). Linking with
		// absolute indices corrupted the child0 tail entry - the 0xB4070000 hint garbage crash.
		DWORD prevRel = tail;                       // relative tail of the existing chain
		for (DWORD k = 0; k < count; k++)
		{
			DWORD rel = relFirst + k;
			BYTE* e = base + (ULONG_PTR)(51200 + rel) * 16;
			*(WORD*)(e + 0) = (WORD)prevRel;
			*(WORD*)(e + 2) = 0;
			e[6] = 0x18;
			BYTE* t = base + (ULONG_PTR)(51200 + prevRel) * 16;
			*(WORD*)(t + 2) = (WORD)rel;            // prev.next = new entry
			prevRel = rel;
		}
		*(WORD*)(hdr + 0) = (WORD)prevRel;          // new tail (relative)
	}
	__except (EXCEPTION_EXECUTE_HANDLER) { Log("varpool: child1 expansion link fault"); return; }
	Log("varpool: child1 EXPANDED +%u entries (rel %u..%u)", count, relFirst, relFirst + count - 1);
}

// child0 (entries 0..51199, absolute indices, header = entry 0): same trick - append a
// fresh range BEYOND the child1 expansion (child1 owns absolute 153744..284807) so the
// two chains never share a slot. +65536 entries to child0, 8 guard tail zero entries.
static void VarPoolExpandChild0(void)
{
	BYTE* base = (BYTE*)(ULONG_PTR)0x1D87B00;
	BYTE* hdr = base;                            // child0 section header = entry 0
	DWORD tail = *(WORD*)(hdr + 0);              // absolute
	if (*(WORD*)(hdr + 2) == 0) { Log("varpool: child0 chain empty at boot - expansion skipped"); return; }
	DWORD first = 284808;
	DWORD count = 330000 - 8;                    // child0 capacity 51200 -> ~381200 (BSS verified clear to 0x2700000)
	__try
	{
		DWORD prev = tail;
		for (DWORD k = 0; k < count; k++)
		{
			DWORD idx = first + k;
			BYTE* e = base + (ULONG_PTR)idx * 16;
			*(WORD*)(e + 0) = (WORD)prev;
			*(WORD*)(e + 2) = 0;
			e[6] = 0x18;
			BYTE* t = base + (ULONG_PTR)prev * 16;
			*(WORD*)(t + 2) = (WORD)idx;
			prev = idx;
		}
		*(WORD*)(hdr + 0) = (WORD)prev;          // new child0 tail
	}
	__except (EXCEPTION_EXECUTE_HANDLER) { Log("varpool: child0 expansion link fault"); return; }
	Log("varpool: child0 EXPANDED +%u entries (abs %u..%u)", count, first, first + count - 1);
}

// ---- PROTECTED POOL RESET v2 (the unlimited-rotations fix) ----
// rizin-proven layout: 153600x16 MT entries at 0x1D87B00, two sections - child0
// (entries 0..51199, header entry0: [+0]=free-tail, [+2]=free-head) and child1
// (51200..153599, header entry51200). Free marker byte+6 == 0x18. Boot-time script
// registrations (labels/functions) are variable entries that are NEVER re-created -
// wiping them kills lookups ("Could not find label"). But map-load script registrations
// leak the previous ones (~12k/rotation) -> "exceeded maximum number of child0/child1
// script variables" after a few rotations.
// v2: snapshot the WHOLE 16-byte entries at boot; at every later map load run the
// ENGINE's own init pair (0x4D8730 rebuilds child0/child1 chains, 0x4D87B0 rebuilds the
// MT chain - it only writes +0/+2/+6), then for each protected entry restore bytes
// +0..+7 (its hash-chain links + type byte) and unlink it from the free chain by fixing
// the neighbours. The allocators either pop the rebuilt chain or scan byte6==0x18 - both
// skip restored entries. TEKNO_POOLSNAP=0 disables (0.5 = log only).
static BYTE g_poolSnap[153600 * 16];   // full entry snapshots
static BYTE g_poolProt[153600];        // 1 = protected (boot registration)
static LONG g_poolSnapDone = 0;

static void VarPoolsProtectedReset(void)
{
	BYTE* base = (BYTE*)(ULONG_PTR)0x1D87B00;
	void (*chainReinit)(void) = (void (*)(void))0x4D8730;
	void* mtReset = (void*)0x4D87B0;
	DWORD prot0 = 0, prot1 = 0;
	// 1) the engine rebuilds both free chains perfectly
	chainReinit();
	__asm
	{
		xor eax, eax
		mov ecx, 0xC800
		call dword ptr [mtReset]
		mov eax, 0xC800
		mov ecx, 0x19000
		call dword ptr [mtReset]
	}
	// 2) restore protected entries and unlink them from the free chains
	__try
	{
		for (DWORD i = 1; i < 153600; i++)
		{
			if (!g_poolProt[i]) continue;
			BYTE* e = base + i * 16;
			WORD prev = *(WORD*)(e + 0);   // free-chain neighbour (engine just built it)
			WORD next = *(WORD*)(e + 2);
			if (prev) *(WORD*)(base + (DWORD)prev * 16 + 2) = next;
			if (next) *(WORD*)(base + (DWORD)next * 16 + 0) = prev;
			if (i < 0xC800)
			{
				if (!prev) *(WORD*)(base + 2) = next;          // child0 head
				if (!next) *(WORD*)(base + 0) = prev;          // child0 tail
				prot0++;
			}
			else
			{
				if (!prev) *(WORD*)(base + (DWORD)0xC800 * 16 + 2) = next;   // child1 head
				if (!next) *(WORD*)(base + (DWORD)0xC800 * 16 + 0) = prev;   // child1 tail
				prot1++;
			}
			for (int k = 0; k < 8; k++) e[k] = g_poolSnap[i * 16 + k];   // links + name + type back
		}
	}
	__except (EXCEPTION_EXECUTE_HANDLER) { Log("poolsnap: restore pass fault"); return; }
	*(DWORD*)(ULONG_PTR)0x1F3BB60 = 0;   // scan hints back to section starts
	*(DWORD*)(ULONG_PTR)0x1F3BB68 = 0;
	*(DWORD*)(ULONG_PTR)0x1F17B38 = prot0;
	*(DWORD*)(ULONG_PTR)0x1F17B3C = prot1;
	Log("poolsnap: protected reset done (prot %u/%u)", prot0, prot1);
}

// ---- HINT REWIND AT MAP LOAD (the rotation survival fix) ----
// rizin-proven: the child0/child1 allocators scan FORWARD from hint counters
// (0x1F3BB60/68) testing byte+6 == 0x18 (their own free marker) and never wrap, so
// entries freed below the hint are invisible and every map load + bot-spawn burst
// pushes the cursor up by ~10k(registrations)+~30k(17 bots spawning) until it hits
// the 51200 child0 cap ("exceeded maximum number of child0 script variables").
// Rewinding the hint to the first free entry makes the freed region reachable again.
// The rewind target is validated by the allocator's OWN test, and the scan skips any
// live entry itself, so this cannot hand out a live slot (the old mono-crash rewind
// used a wrong test - u16==0 matched live entries). Doing it at the 1344 fetch puts
// the cursor back BEFORE each rotation's spawn burst. TEKNO_NO_HINTREWIND=1 disables.
static void VarPoolRewindAtLoad(void)
{
    return; // iw5bw-port (fix41): DISABLED - the init VM crash signature tracks this feature
    return;
	BYTE* base = (BYTE*)(ULONG_PTR)0x1D87B00;
	DWORD h0 = *(DWORD*)(ULONG_PTR)0x1F3BB60, h1 = *(DWORD*)(ULONG_PTR)0x1F3BB68;
	if (h0 > 512)
	{
		DWORD f = 0;
		__try { for (DWORD i = 1; i < h0 && i < 0xC800; i++) if (base[i * 16 + 6] == 0x18) { f = i; break; } }
		__except (EXCEPTION_EXECUTE_HANDLER) { return; }
		if (f && f < h0) { *(DWORD*)(ULONG_PTR)0x1F3BB60 = f; Log("varpool: load-rewind child0 %08X -> %d", h0, f); }
	}
	if (h1 > 90112)   // child1 hint is SECTION-RELATIVE (0..102400): ~88% of the section
	{
		DWORD f = 0;
		__try { for (DWORD i = 0xC800; i < 153600; i++) if (base[i * 16 + 6] == 0x18) { f = i; break; } }
		__except (EXCEPTION_EXECUTE_HANDLER) { return; }
		if (f) { *(DWORD*)(ULONG_PTR)0x1F3BB68 = f - 0xC800; Log("varpool: load-rewind child1 %08X -> %d (entry %d)", h1, f - 0xC800, f); }
	}
}

static void* __cdecl HookFindAsset(int type, int nameSL, int wait)
{
    if (type != 0x27 || !nameSL) return g_orig(type, nameSL, wait);
    const char* name = (const char*)(ULONG_PTR)nameSL;
    InterlockedIncrement(&g_hits);
    NoteProgress(); if (!g_gameTid) g_gameTid = GetCurrentThreadId();
    // the running map, dvar-free: the engine fetches maps/mp/<map> (the map script) on every map load.
    // WriteWaypointSelector() uses it when the "mapname" dvar is not readable yet.
    if (name && !_strnicmp(name, "maps/mp/", 8) && !strchr(name + 8, '/') && name[8] && name[8] == 'm' && name[9] == 'p' && name[10] == '_')
    {
        strncpy(g_curMap, name + 8, 63); g_curMap[63] = 0;   // only maps/mp/mp_* (the map script), never our bots* scripts
    }
#ifdef TEKNO_NO_BOTS
    if (g_hits <= 20) Log("fetch #%ld %s", g_hits, SafeName(name));
#else
    if (g_hits <= 400) Log("fetch #%ld %s", g_hits, SafeName(name));
#endif
    // every map load starts with codescripts/delete ("1344"): count the loads, reset the
    // per-load diagnostics, and give the script-variable pools a full engine-native reset
    if (name && !strcmp(name, "1344"))
    {
        g_mapLoads++; g_builtDbg = 0; g_readyDbg = 0; g_hangDumps = 0; g_loadActive = 1;
        if (GetEnvironmentVariableA("TEKNO_NO_HINTREWIND", NULL, 0) == 0) VarPoolRewindAtLoad();
        // EXPANSION PARKED: the MT array is 102400 entries (child0 0..51199, child1
        // 51200..102399 - the second init call is (from 51200, count 51200), NOT 102400),
        // and everything past 0x1E4FB00 is OTHER engine BSS globals. Chaining entries
        // there gets them overwritten - the expansion silently vanished. Needs a full RE
        // of both allocators and the BSS layout before it can be enabled safely.
        if (GetEnvironmentVariableA("TEKNO_POOL_EXPAND", NULL, 0) == 1) VarPoolExpandChild1();
        // child0 expansion PARKED too: entries past 102400 are beyond the real MT array
        // (it ends at 0x1E4FB00) - foreign globals live there.
        if (GetEnvironmentVariableA("TEKNO_POOL_EXPAND", NULL, 0) == 1) VarPoolExpandChild0();
        if (!g_poolSnapDone)
        {
            // first map load: snapshot whatever is live - exactly the boot-time script/label registrations
            BYTE* base = (BYTE*)(ULONG_PTR)0x1D87B00;
            DWORD prot = 0;
            __try
            {
                memcpy(g_poolSnap, base, sizeof(g_poolSnap));
                for (DWORD i = 1; i < 153600; i++) { g_poolProt[i] = (g_poolSnap[i * 16 + 6] != 0x18) ? 1 : 0; if (g_poolProt[i]) prot++; }
            }
            __except (EXCEPTION_EXECUTE_HANDLER) { }
            InterlockedExchange(&g_poolSnapDone, 1);
            Log("poolsnap: boot snapshot taken (%lu protected entries)", prot);
        }
        // poolsnap v2 still breaks label lookups at rotation (the registration hash chains are
        // rebuilt by the engine in ways the snapshot cannot faithfully restore): OFF by default,
        // enable only for experiments with TEKNO_POOLSNAP=1
        else if (GetEnvironmentVariableA("TEKNO_POOLSNAP", NULL, 0) == 1)
        {
            VarPoolsProtectedReset();
        }
        Log("map load #%ld begins: built-cache %d entries, pending stack %p (%lu bytes), rot-fix %d", g_mapLoads, g_builtCount, g_pendingStack, g_pendingStackLen, g_rotFix);
    }
    if (!g_rotFix)
    {
        // diagnostic mode (GSC_ROT_FIX=0): the loader exactly as it was before the rotation fix - a script
        // built on an earlier map is answered with its bare header: no stack parked, ReadyHook not armed.
        void* built = BuiltLookup(name);
        if (g_builtDbg < 12) { g_builtDbg++; Log("fetch %s: built-cache has %d, hit=%d, names=[%s|%s|%s]", SafeName(name), g_builtCount, built ? 1 : 0, g_builtCount > 0 ? g_builtTab[0].name : "", g_builtCount > 1 ? g_builtTab[1].name : "", g_builtCount > 2 ? g_builtTab[2].name : ""); }
        if (built)
        {
            SptHeader* bh = (SptHeader*)built;
            Log("built-cache HIT #%ld %s (OLD BEHAVIOUR) -> hdr %p (len=%u len2+1=%u code=%u data=%08X dataEnd=%08X) parked stack: %s",
                g_hits, SafeName(name), bh, bh->len, bh->len2 + 1, bh->fieldC + 1, bh->data, bh->dataEnd, g_pendingStack ? "YES" : "NONE");
            g_hitArmed = 3; g_hitArmLen = bh->len2 + 1;
            return built;
        }
    }
    // (the old "another load is in flight" guard is gone: the engine legitimately asks for our
    //  scripts as required-dependencies while another of ours is being linked - blocking that
    //  was the "unknown function" crash. Real cycles cannot happen: the engine loads each script once.)

    // Stock scripts are requested by token id as a decimal string ("987"). Resolve it to the
    // engine path so custom_scripts\<path>.gsc can override it (universal entry point: e.g.
    // maps/mp/_load.gsc is loaded on every map and before any gametype).
    char resolved[MAX_PATH]; const char* lookup = name; int cameById = 0;
    if (name[0] >= '0' && name[0] <= '9')
    {
        int isNum = 1; for (const char* q = name; *q; ++q) if (*q < '0' || *q > '9') { isNum = 0; break; }
        if (isNum && HotTokenName(strtoul(name, NULL, 10), resolved, sizeof(resolved)))
        {
            lookup = resolved;
            if (g_idResolvedDbg < 600) { g_idResolvedDbg++; Log("fetch id %s -> %s", name, resolved); }
            name = resolved;   // everything below (log, cache, console, built cache) speaks the engine path
            cameById = 1;
        }
    }
    // iw5bw-port: the preload trigger - the gametype scripts are fetched through this hook by
    // TOKEN ID (the name above resolves to maps/mp/gametypes/<gt> only here), and Scr_LoadScript
    // (LoadScriptHook) never sees their names on war/TDM servers (bw84/bw85).
    if (g_preloadCount > 0 && !g_preloadDone && name && strncmp(name, "maps/mp/gametypes/", 18) == 0)
    {
        static const char* probe2[] = { "maps/mp/gametypes/_globallogic", "maps/mp/_utility", "maps/mp/gametypes/_damage", "maps/mp/gametypes/_playerlogic", "maps/mp/gametypes/_gamelogic" };
        for (int k = 0; k < 5; k++)
        {
            SptHeader* oh = (SptHeader*)g_orig(0x27, (int)(ULONG_PTR)probe2[k], 1);
            if (oh && oh->len2 > 0 && oh->fieldC > 0 && (!g_templateHeader || oh->len2 > g_templateHeader->len2))
            {
                if (!g_templateHeader) g_templateHeader = (SptHeader*)HeapAlloc(g_heap, HEAP_ZERO_MEMORY, sizeof(SptHeader));
                *g_templateHeader = *oh;
                Log("p90guard: template <- %s (len2=%u code=%u)", probe2[k], oh->len2, oh->fieldC + 1);
            }
        }
        if (g_templateHeader)
        {
            g_preloadDone = 1;
            for (int i = 0; i < g_preloadCount; i++)
            {
                if (g_inflightCount < 16) { strncpy(g_inflight[g_inflightCount++], g_preloadList[i], 95); g_inflight[g_inflightCount-1][95] = 0; }
                int r = ((LoadScriptStubFn)g_loadScriptStub)(g_preloadList[i]);
                g_inflightCount--;
                Log("p90guard: preload %s -> %d", g_preloadList[i], r);
            }
        }
    }

    char path[MAX_PATH];
    int n = _snprintf(path, sizeof(path) - 1, "%s\\%s", g_root, lookup);
    if (n <= 0 || n >= (int)sizeof(path) - 1) return g_orig(type, nameSL, wait);
    for (char* p = path; *p; ++p) if (*p == '/') *p = '\\';

    // TeknoGSC: a pair next to the source (hand-built with pack_gsc.py, e.g. stock overrides) is
    // used as is. Otherwise the source is recompiled on every map load (no cache) and the pair is
    // read from <custom_scripts>\.cache\ (scratch output, always overwritten).
    char pairPath[MAX_PATH]; strncpy(pairPath, path, sizeof(pairPath) - 1); pairPath[sizeof(pairPath) - 1] = 0;
    {
        HANDLE hp = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
        if (hp == INVALID_HANDLE_VALUE)
        {
            // No hand-built pair: the pair for this script lives in the cache. TryHotCompile
            // recompiles the source and returns 1 only when it compiled; the cache path must be
            // used regardless.
            char cp[MAX_PATH];
            if (CachePathFor(name, "", cp, sizeof(cp))) strncpy(pairPath, cp, sizeof(pairPath) - 1);
            TryHotCompile(path, name);
        }
        else CloseHandle(hp);
    }

    HANDLE h = CreateFileA(pairPath, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (h == INVALID_HANDLE_VALUE && !(g_rotFix && BuiltFind(name)))
    {
        // a stock script without a pair of ours (one of ours whose cache pair vanished is served from its
        // built entry below, so it does not come here)
        void* o = g_orig(type, nameSL, wait);
        SptHeader* oh = (SptHeader*)o;
        if (oh && oh->len2 > 0 && oh->fieldC > 0 && (!g_templateHeader || oh->len2 > g_templateHeader->len2))
        {
            if (!g_templateHeader) g_templateHeader = (SptHeader*)HeapAlloc(g_heap, HEAP_ZERO_MEMORY, sizeof(SptHeader));
            *g_templateHeader = *oh;
            Log("template header <- %s (len=%u len2=%u code=%u)", name, oh->len, oh->len2, oh->fieldC + 1);
        }
        if (g_builtDbg < 12 && g_mapLoads > 1) { Log("fetch #%ld %s: no pair -> stock header %p", g_hits, SafeName(name), o); }
        return o;
    }

    DWORD size = 0;
    BYTE* stackBlob = (h == INVALID_HANDLE_VALUE) ? NULL : ReadWholeFile(h, &size);
    if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
    if (!stackBlob)
    {
        BuiltEntry* be = BuiltFind(name);
        if (!be) { Log("short read on %s", name); return g_orig(type, nameSL, wait); }
        Log("built-cache HIT #%ld %s: pair missing - serving the memory copy (stack %lu, code %lu)", g_hits, name, be->stackLen, be->codeLen);
    }

    DWORD codeSize = 0; BYTE* code = NULL;
    if (stackBlob)
    {
        char cpath[MAX_PATH]; _snprintf(cpath, sizeof(cpath) - 1, "%s.code", pairPath);
        HANDLE hc = CreateFileA(cpath, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
        if (hc != INVALID_HANDLE_VALUE) { code = ReadWholeFile(hc, &codeSize); CloseHandle(hc); }
    }


    // ---- re-fetch of a script we built on an earlier map load (map change, map_restart): re-deliver it.
    // The engine dropped the previous map's scripts and reloads this one from the header: it streams len2+1
    // stack bytes into fresh temp memory and re-parses the bytecode. So: pristine bytecode back into the
    // block (it patches operands in place, and a re-parse of patched bytes desynchronises), the stack
    // parked again for ReadRawFileHook, ReadyHook armed. Same header, same block address: every far call
    // fixed up for this map resolves to the block this map parses.
    if (g_rotFix)
    {
        BuiltEntry* b = BuiltFind(name);
        if (b && b->hdr)
        {
            // the pair as it is NOW (maps/mp/bots_wp_cur is recompiled for the new map by TryHotCompile
            // above); the memory copy when the pair vanished (cache cleared under us)
            BYTE*  stk    = stackBlob ? stackBlob : b->stack;   DWORD stkLen = stackBlob ? size : b->stackLen;
            BYTE*  cd     = code ? code : b->pristine;           DWORD cdLen  = code ? codeSize : b->codeLen;
            const char* src = stackBlob ? "pair on disk" : "memory copy";
            if (!stk || !stkLen || !cd || !cdLen)
            {
                Log("built-cache HIT #%ld %s: no bytecode to deliver (disk %p/%lu, memory %p/%lu) - rebuilding", g_hits, name, stackBlob, size, b->stack, b->stackLen);
            }
            else
            {
                int changed = (cdLen != b->codeLen || !b->pristine || memcmp(cd, b->pristine, cdLen) != 0);
                BYTE* cb = b->code;
                if (cdLen + 16 > b->codeCap)
                {
                    // the script grew between two map loads (source edited): a new block. The old one stays
                    // mapped - it is unreachable once the engine dropped the previous map, and freeing it
                    // could pull the ground from under a stale pointer.
                    DWORD cap = CodeCapFor(cdLen + 16);
                    BYTE* nb = AllocCodeNear((void*)(ULONG_PTR)b->hdr->data, cap);
                    if (!nb) Log("built-cache HIT #%ld %s: code grew to %lu and VirtualAlloc failed - serving the previous block", g_hits, name, cdLen);
                    else { BYTE* old = b->code; cb = nb; b->code = cb; b->codeCap = cap; Log("built-cache HIT #%ld %s: code grew %lu -> %lu, new block %p (old %p kept)", g_hits, name, b->codeLen, cdLen, cb, old); }
                }
                memset(cb, 0, b->codeCap); memcpy(cb, cd, cdLen);   // pristine bytecode: the engine re-parses and re-patches
                if (changed) { if (b->pristine) HeapFree(g_heap, 0, b->pristine); b->pristine = HeapDup(cd, cdLen); b->codeLen = cdLen; }
                if (b->stack) HeapFree(g_heap, 0, b->stack);
                b->stack = HeapDup(stk, stkLen); b->stackLen = stkLen;
                if (!IsReadable((LPCVOID)(ULONG_PTR)b->hdr->data, stkLen) && g_templateHeader)
                {   // the stock asset the header borrowed its handle from is gone (zone reloaded elsewhere): borrow the current template's
                    Log("built-cache HIT #%ld %s: rawfile handle %08X not readable for %lu bytes - using the template's %08X", g_hits, name, b->hdr->data, stkLen, g_templateHeader->data);
                    b->hdr->data = g_templateHeader->data;
                }
                b->hdr->len     = stkLen;
                b->hdr->len2    = stkLen - 1;
                b->hdr->fieldC  = cdLen ? cdLen - 1 : 0;
                b->hdr->dataEnd = (unsigned int)(ULONG_PTR)cb;
                // park the stack for the engine's DB_ReadRawFile and answer "not loading" for this name
                BYTE* parked = stackBlob ? stackBlob : HeapDup(stk, stkLen);
                stackBlob = NULL;   // ownership moves to g_pendingStack
                EnterCriticalSection(&g_lock);
                if (g_pendingStack) HeapFree(g_heap, 0, g_pendingStack);
                if (g_pendingCode)  HeapFree(g_heap, 0, g_pendingCode);
                g_pendingStack = parked; g_pendingStackLen = stkLen;
                strncpy(g_pendingName, name, sizeof(g_pendingName) - 1); g_pendingName[sizeof(g_pendingName) - 1] = 0;
                g_pendingCode  = NULL;  g_pendingCodeLen  = 0;
                g_pendingHeader = NULL; g_pendingCodeOver = TRUE;
                strncpy(g_readyName, name, sizeof(g_readyName) - 1); g_readyName[sizeof(g_readyName) - 1] = 0;
                g_readyIsNew = 1;
                LeaveCriticalSection(&g_lock);
                if (code) HeapFree(g_heap, 0, code);
                InterlockedIncrement(&b->loads);
                g_hitArmed = 3; g_hitArmLen = stkLen;
                Log("built-cache HIT #%ld %s: re-delivered for map load #%ld (stack %lu/%s, code %lu%s, block %p, loads %ld) - stack parked, ReadyHook armed",
                    g_hits, name, g_mapLoads, stkLen, src, cdLen, changed ? " CHANGED" : "", cb, b->loads);
                return b->hdr;
            }
        }
    }

    if (!stackBlob)
    {
        // (a built entry whose pair vanished and whose memory copy is unusable: hand the engine its own answer)
        void* o = g_orig(type, nameSL, wait);
        Log("built-cache HIT #%ld %s: nothing to deliver - stock header %p", g_hits, name, o);
        return o;
    }

    SptHeader* orig = (SptHeader*)g_orig(type, nameSL, wait);

    // capture template from real stock assets (overrides too)
    if (orig && orig->len2 > 0 && orig->fieldC > 0 && (!g_templateHeader || orig->len2 > g_templateHeader->len2))
    {
        if (!g_templateHeader) g_templateHeader = (SptHeader*)HeapAlloc(g_heap, HEAP_ZERO_MEMORY, sizeof(SptHeader));
        *g_templateHeader = *orig;
        TplSpanSet(orig->data, orig->data + orig->len2 + orig->fieldC + 64);
        Log("template header <- %s (len=%u len2=%u code=%u)", name, orig->len, orig->len2, orig->fieldC + 1);
    }

    // ---- replacement of a stock script (loaded by token id): our file takes the whole slot ----
    // The engine asked for a stock id (e.g. 943 = _callbacksetup) and we have a hot-compiled .gsc
    // for it. Such a file REPLACES the stock script wholesale (it must keep the stock functions it
    // wants to keep), so it is sized like a brand-new script and is not bound by the stock slot.
    // Only sources built by the loader qualify (cache pair, no hand-built pair next to the source).
    // NOT for the gametype / _callbacksetup / codescripts: the engine registers callbacks and main()
    // IN THE HEADER of scripts it loads itself; handing it a copy of the header (the new-script
    // path) loses those registrations -> clean "Server Shutdown" before the map starts (verified).
    BOOL replaceById = FALSE;
    if (orig && orig->len2 && cameById) replaceById = TRUE;

    // ---- brand-new script: placeholder (len2 == 0) or NULL, or a stock-id replacement ----
    if (!orig || orig->len2 == 0 || replaceById)
    {
        if (!g_templateHeader)
        {
            Log("NEW script %s: no template header yet - cannot build asset", name);
            HeapFree(g_heap, 0, stackBlob); if (code) HeapFree(g_heap, 0, code);
            return orig;
        }
        // The template only lends its fastfile handle. We set len/len2 to OUR sizes:
        // the engine allocates len2+1 bytes and streams that many from the handle's
        // offset (whatever bytes those are - we overwrite the destination in ReadRawFileHook).

        DWORD cap = CodeCapFor(codeSize + 16);
        BYTE* cb = AllocCodeNear((void*)(ULONG_PTR)g_templateHeader->data, cap);
        if (!cb) { Log("VirtualAlloc failed for %s", name); HeapFree(g_heap, 0, stackBlob); if (code) HeapFree(g_heap, 0, code); return orig; }
        memset(cb, 0, cap);
        if (code) memcpy(cb, code, codeSize);     // cb[0] = OP_End marker; code at cb+1

        SptHeader* nh = (SptHeader*)HeapAlloc(g_heap, HEAP_ZERO_MEMORY, sizeof(SptHeader));
        *nh = *g_templateHeader;                  // real fastfile handle -> engine can stream
        nh->len     = size;                       // our stack length (uncompressed == compressed as far as the engine cares)
        nh->len2    = size - 1;                   // engine reads len2+1 = size bytes
        nh->fieldC  = codeSize ? (codeSize - 1) : 0;
        nh->dataEnd = (unsigned int)(ULONG_PTR)cb;
        // iw5bw-port fix (fix17): the engine registers every function address of a loaded script
        // as funcAddr = data + len + codeOffset (FUN_004d6800/0x4d6895 path; len = nh->len = our
        // stack size). With the template's zone pointer in `data` every function of every built
        // script registered inside an unrelated stock asset's zone buffer and the first far call
        // jumped into freed zone memory (0x4DECA6, read @0x22E8xxxx - smoke b3k/h2a2).
        // data = cb - len makes funcAddr = cb + codeOffset: EXACTLY our block.
        nh->data    = (unsigned int)(ULONG_PTR)(cb - size);

        EnterCriticalSection(&g_lock);
        if (g_pendingStack) HeapFree(g_heap, 0, g_pendingStack);
        if (g_pendingCode)  HeapFree(g_heap, 0, g_pendingCode);
        g_pendingStack = stackBlob; g_pendingStackLen = size;
        strncpy(g_pendingName, name, sizeof(g_pendingName) - 1); g_pendingName[sizeof(g_pendingName) - 1] = 0;
        g_pendingCode  = NULL;  g_pendingCodeLen  = 0;
        g_pendingHeader = NULL; g_pendingCodeOver = TRUE;
        strncpy(g_readyName, name, sizeof(g_readyName) - 1); g_readyName[sizeof(g_readyName) - 1] = 0;
        g_readyIsNew = 1;
        LeaveCriticalSection(&g_lock);
        // remember everything the next map load needs to serve this script again (see "map rotation"); a
        // rebuild of an entry that could not be delivered any more replaces that entry instead of growing
        BuiltEntry* b = BuiltFind(name);
        if (!b && g_builtCount < 32) b = &g_builtTab[g_builtCount++];
        if (b)
        {
            if (b->code && b->code != cb) Log("built-cache: entry %s rebuilt, block %p replaces %p", name, cb, b->code);
            strncpy(b->name, name, 95); b->name[95] = 0;
            b->hdr = nh; b->code = cb; b->codeCap = cap;
            if (b->pristine) HeapFree(g_heap, 0, b->pristine); if (b->stack) HeapFree(g_heap, 0, b->stack);
            b->pristine = HeapDup(code, codeSize); b->codeLen = codeSize;
            b->stack = HeapDup(stackBlob, size); b->stackLen = size;
            b->loads = 1;
        }
        else Log("built-cache full (32): %s is rebuilt from its pair on every map load", name);
        // iw5bw-port: load the sidecar into the entry and link what we can
        {
            char sc[MAX_PATH];
            if (CachePathFor(name, ".imports", sc, sizeof(sc)))
            {
                HANDLE hs = CreateFileA(sc, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
                if (hs != INVALID_HANDLE_VALUE)
                {
                    DWORD sz = GetFileSize(hs, NULL);
                    BYTE* buf = HeapAlloc(g_heap, 0, sz + 1);
                    DWORD rd = 0; ReadFile(hs, buf, sz, &rd, NULL); CloseHandle(hs); buf[rd] = 0;
                    if (b) { if (b->sidecar) HeapFree(g_heap, 0, b->sidecar); b->sidecar = (char*)buf; }
                    else HeapFree(g_heap, 0, buf);
                }
            }
        }
        if (b) BwLinkEntry(b);
        if (code) HeapFree(g_heap, 0, code);
        Log("NEW script %s (stack %lu/%u, code %lu, block %p cap %lu, map load #%ld) -> built-cache entry %d", name, size, nh->len2 + 1, codeSize, cb, cap, g_mapLoads, g_builtCount);
        ConPrint("[GSC] loaded %s (new script, %lu bytes)\n", name, codeSize);
        return nh;
    }

    // ---- override of a stock script ----
    BOOL stackOver = size > (orig->len2 + 1);
    BOOL codeOver  = code && codeSize > (orig->fieldC + 1);
    SptHeader* hdr = orig;

    if (codeOver)
    {
        // bytecode is executed straight from the asset region; give it its own RX block
        BYTE* cb = AllocCodeNear((void*)(ULONG_PTR)orig->data, codeSize + 16);
        if (cb)
        {
            memset(cb, 0, codeSize + 16);
            memcpy(cb, code, codeSize);
            hdr = (SptHeader*)HeapAlloc(g_heap, HEAP_ZERO_MEMORY, sizeof(SptHeader));
            *hdr = *orig;
            hdr->dataEnd = (unsigned int)(ULONG_PTR)cb;
            hdr->fieldC  = codeSize - 1;
        }
    }
    if (stackOver)
    {
        // The engine sizes the stack buffer from len2+1 and streams len2+1 bytes from
        // the fastfile handle; raising len2 would read past the fastfile section. A
        // truncated stack is a corrupt script (its last literals are gone), so refuse the
        // override and leave the stock script in place rather than loading broken bytecode.
        Log("override %s REFUSED: stack %lu > stock slot %u", name, size, orig->len2 + 1);
        ConPrint("[GSC] OVERRIDE REFUSED: %s - its stack (%lu bytes) is larger than the stock slot (%u bytes). The stock script stays active. Shrink the script (fewer/shorter strings, split code into another file).\n", name, size, orig->len2 + 1);
        HeapFree(g_heap, 0, stackBlob); if (code) HeapFree(g_heap, 0, code);
        return orig;
    }

    EnterCriticalSection(&g_lock);
    if (g_pendingStack) HeapFree(g_heap, 0, g_pendingStack);
    if (g_pendingCode)  HeapFree(g_heap, 0, g_pendingCode);
    g_pendingStack = stackBlob; g_pendingStackLen = size;
    strncpy(g_pendingName, name, sizeof(g_pendingName) - 1); g_pendingName[sizeof(g_pendingName) - 1] = 0;
    g_pendingCode  = code; g_pendingCodeLen = codeSize;
    g_pendingHeader = hdr; g_pendingCodeOver = codeOver;
    strncpy(g_readyName, name, sizeof(g_readyName) - 1); g_readyName[sizeof(g_readyName) - 1] = 0;
    g_readyIsNew = 0;
    LeaveCriticalSection(&g_lock);

    Log("override queued %s (stack %lu/%u, code %lu/%u%s) hits=%ld",
        name, size, orig->len2 + 1, codeSize, orig->fieldC + 1, codeOver ? " code->RX" : "", g_hits);
    return hdr;
}


static void __cdecl ReadRawFileHook(void* rawfile, void* dst, int len)
{
    BYTE* blob = NULL; DWORD blen = 0;
    NoteProgress();
    EnterCriticalSection(&g_lock);
    if (g_pendingStack) { blob = g_pendingStack; blen = g_pendingStackLen; g_pendingStack = NULL; g_pendingStackLen = 0; }
    LeaveCriticalSection(&g_lock);

    g_origReadRaw(rawfile, dst, len);   // keep the engine's file-position bookkeeping

    if (!blob && g_hitArmed > 0 && (DWORD)len == g_hitArmLen)
    {
        // diagnostic: the engine streamed the stack of a script we just answered from the built cache - if
        // nothing was parked, the engine keeps whatever the stock rawfile produced (a corrupt script)
        g_hitArmed--;
        Log("readraw: %d bytes streamed with NO stack parked (rawfile=%p, ready='%s') - engine keeps the rawfile bytes", len, rawfile, g_readyName);
    }
    if (blob)
    {
        int n = (int)blen < len ? (int)blen : len;
        memcpy(dst, blob, n);
        // A bridge override is far SHORTER than the stock stack map (infect: 876 into 8040). The
        // engine reads len2+1 bytes for this script and other stock scripts index into the stock
        // layout; zeroing the tail left them on invalid descriptors and the VM created an array
        // with a bogus count ~15 s after the first bot walked ("MT_AllocIndex: failed allocation
        // of -344 bytes"). g_origReadRaw has just streamed the STOCK map into dst: keep it there.
        if (n < len) Log("override tail: %d stock bytes kept past our %d", len - n, n);
        HeapFree(g_heap, 0, blob);
        InterlockedIncrement(&g_served);
        Log("override delivered stack: %lu bytes into a %d-byte read (served=%ld)", blen, len, g_served);

        // in-place bytecode patch when the stock code slot is big enough
        if (!g_pendingCodeOver && g_pendingCode && g_pendingHeader)
        {
            SptHeader* h = g_pendingHeader;
            BYTE* codeDst = (BYTE*)(ULONG_PTR)(h->dataEnd);   // OP_End marker lives here
            DWORD cap = h->fieldC + 1;
            if (g_pendingCodeLen <= cap)
            {
                DWORD op; VirtualProtect(codeDst, cap, PAGE_EXECUTE_READWRITE, &op);
                memcpy(codeDst, g_pendingCode, g_pendingCodeLen);
                if (g_pendingCodeLen < cap) memset(codeDst + g_pendingCodeLen, 0, cap - g_pendingCodeLen);
                VirtualProtect(codeDst, cap, op, &op);
                h->fieldC = g_pendingCodeLen - 1;
                Log("code patched in place: %lu bytes (slot %lu)", g_pendingCodeLen, cap);
                ConPrint("[GSC] loaded %s (override, %lu bytes)\n", SafeName(g_pendingName), g_pendingCodeLen);
            }
            HeapFree(g_heap, 0, g_pendingCode); g_pendingCode = NULL; g_pendingCodeLen = 0;
            g_pendingHeader = NULL;
        }
    }
}

// ---- Hook 4: Scr_LoadScript. Preloads brand-new scripts once a real template exists. ----
static int __cdecl LoadScriptHook(const char* name)
{
    if (InterlockedCompareExchange(&g_preloadListLoaded, 1, 0) == 0) LoadPreloadList();


    // Preload brand-new scripts on the very first Scr_LoadScript call of the map.
    // By then the engine has already loaded _globallogic/_utility directly (not through
    // this wrapper), so a real template header is available: ask the engine for it.
    // Preload once the engine asks for a gametype script: by then _globallogic/_utility are
    // fully loaded (their headers are real), and the gametype script is deserialized AFTER
    // this call returns - so far calls into preloaded scripts resolve.
    // Trigger on the ACTIVE gametype script (maps/mp/gametypes/<g_gametype>): by then the whole
    // stock dependency chain (_utility, _class, _rank, _killstreaks, ...) is loaded, so far
    // calls from our scripts into stock ones resolve (gsc-tool emits them as inline names,
    // which the engine turns into canonical-string slots at link time).
    // Preload is intentionally NOT hooked to an early fetch any more: brand-new scripts are
    // pulled in on demand when a script references them (DB_FindXAssetHeader -> HookFindAsset),
    // which happens from InitGame (_tweakables::init -> _tekno_entry::start -> ...::init), i.e. AFTER
    // the whole stock dependency chain is loaded, so far calls into stock scripts resolve.
    // Trigger on the gametype script itself (dm): it is the LAST stock script fetched before
    // dm::main() runs, i.e. after _utility/_globallogic/... are loaded, so stock far-call slots
    // (366 = _utility etc.) already exist in the string table and resolve to the engine's ids.
    if (g_preloadCount > 0 && !g_preloadDone && name && strncmp(name, "maps/mp/gametypes/", 17) == 0) Log("preload: trigger-check name='%s' (done=%d)", SafeName(name), g_preloadDone);
    if (g_preloadCount > 0 && !g_preloadDone && name && strncmp(name, "maps/mp/gametypes/", 18) == 0)   // iw5bw-port: any gametype (war/TDM/dm/...)

    {
        // Need a template with a large stack slot; the tiny early scripts won't do.
        // Ask the engine for the big stock scripts that are already loaded by now.
        static const char* probe[] = { "maps/mp/gametypes/_globallogic", "maps/mp/_utility", "maps/mp/gametypes/_damage", "maps/mp/gametypes/_playerlogic", "maps/mp/gametypes/_gamelogic" };
        for (int k = 0; k < 5; k++)
        {
            SptHeader* oh = (SptHeader*)g_orig(0x27, (int)(ULONG_PTR)probe[k], 1);
            if (oh && oh->len2 > 0 && oh->fieldC > 0 && (!g_templateHeader || oh->len2 > g_templateHeader->len2))
            {
                if (!g_templateHeader) g_templateHeader = (SptHeader*)HeapAlloc(g_heap, HEAP_ZERO_MEMORY, sizeof(SptHeader));
                *g_templateHeader = *oh;
                TplSpanSet(oh->data, oh->data + oh->len2 + oh->fieldC + 64);
                Log("template header <- %s (len2=%u code=%u)", probe[k], oh->len2, oh->fieldC + 1);
            }
        }
        if (g_templateHeader)
        {
            g_preloadDone = 1;
            for (int i = 0; i < g_preloadCount; i++)
            {
                if (g_inflightCount < 16) { strncpy(g_inflight[g_inflightCount++], g_preloadList[i], 95); g_inflight[g_inflightCount-1][95] = 0; }
                int r = ((LoadScriptStubFn)g_loadScriptStub)(g_preloadList[i]);
                g_inflightCount--;
                Log("preload: %s -> %d", g_preloadList[i], r);
            }
        }
    }
    int r = ((LoadScriptStubFn)g_loadScriptStub)(name);
    return r;
}

static void InstallLoadScriptHook(BYTE* base, LONG_PTR preferred)
{
    BYTE* fn = base + (0x4D7080 - preferred);
    static const int PROLOGUE = 9;   // 83 EC 08 | 56 | 68 00 08 00 00  (all before the first call)
    if (fn[0] != 0x83 || fn[1] != 0xEC) { Log("load-hook: unexpected prologue"); return; }
    memcpy(g_loadScriptStub, fn, PROLOGUE);
    g_loadScriptStub[PROLOGUE] = 0xE9;
    *(LONG*)(g_loadScriptStub + PROLOGUE + 1) = (LONG)((LONG_PTR)(fn + PROLOGUE) - (LONG_PTR)(g_loadScriptStub + PROLOGUE + 5));
    DWORD op; VirtualProtect(g_loadScriptStub, sizeof(g_loadScriptStub), PAGE_EXECUTE_READWRITE, &op);
    VirtualProtect(fn, PROLOGUE, PAGE_EXECUTE_READWRITE, &op);
    fn[0] = 0xE9;
    *(LONG*)(fn + 1) = (LONG)((LONG_PTR)(void*)LoadScriptHook - (LONG_PTR)(fn + 5));
    if (PROLOGUE > 5) memset(fn + 5, 0x90, PROLOGUE - 5);
    VirtualProtect(fn, PROLOGUE, op, &op);
    Log("load-hook: %p -> %p", fn, LoadScriptHook);
}

#endif // GSC_HOOK_CORE_H
