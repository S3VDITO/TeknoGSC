// d3d9.dll - early-load proxy for iw5mp_server.exe.
//
// The server imports exactly one symbol from d3d9.dll (Direct3DCreate9), and
// never calls it in dedicated mode. Windows loads this DLL before the engine's
// entry point runs, which is the only moment that precedes the first script
// load - Mono (and therefore InfinityScript) only starts after the first map.
//
// We install the scriptparsetree detour right here in DllMain, then forward
// Direct3DCreate9 to the real system d3d9.dll so nothing else changes.
//
// Build (MSVC x86):  cl /LD /O2 /DWIN32_LEAN_AND_MEAN d3d9.c hook_core.h /link kernel32.lib /OUT:d3d9.dll

#include <windows.h>
#include <stdio.h>
#include <stdarg.h>
static unsigned TplSpanLoCache = 0, TplSpanHiCache = 0;
unsigned TplSpanLo(void) { return TplSpanLoCache; }
unsigned TplSpanHi(void) { return TplSpanHiCache; }
void TplSpanSet(unsigned lo, unsigned hi) { TplSpanLoCache = lo; TplSpanHiCache = hi; }
#include "hook_core.h"
char g_curMap[64] = "";   // the map script the engine fetched last (maps/mp/<map>), set in hook_core.h HookFindAsset

HANDLE g_log = INVALID_HANDLE_VALUE;   // single definition shared by both TUs
// hang-watchdog / map-load state (shared by every TU that logs - see hook_core.h)
volatile LONG g_progress = 0; volatile LONG g_loadActive = 0; volatile DWORD g_progressTick = 0;
LONG g_mapLoads = 0; int g_hitArmed = 0; DWORD g_hitArmLen = 0;

extern int InstallAddTestClientHook(void);
extern void InstallMemDiag(void);
extern void InstallCrashCatch(void);
extern void InstallBotCmd(void);
extern void DumpStringList(void);
extern void DumpStringListLate(void);
extern void InstallConLog(void);
extern void InstallStockDump(void);
extern void InstallFixupFix(void);
extern void SoftenDeferredImportFatal(void);
const char* CanonNameFor(int id);
unsigned BwFuncAddrForPub(int scriptObj, int nameId);
extern void SoftenDeferredImportFatal(void);
extern void SoftenDeferredImportFatalInner(void);   // hook_core.h (iw5bw-port p90 guard)
extern void InstallFarLog(void);
extern void InstallComErrorLog(void);
extern void InstallScrErrorLog(void);
extern void InstallSysErrorLog(void);
extern void InstallExitLog(void);
extern void InstallCase3Log(void);
extern void InstallStackDump(void);
extern void InstallSlFnLog(void);
extern void InstallFarFnLog(void);
extern void InstallReqLog(void);
extern void InstallReqLog2(void);
extern void InstallErrLog(void);
extern void ConLog_Enable(int on);
extern void InstallSpawnWatch(void);


typedef void* (WINAPI *D3D9CreateFn)(UINT);

DWORD g_lastRawLen = 0;
static HMODULE g_realD3d9 = NULL;

// THE POOL WALL FIX (rizin-proven layout): the MT variable array at 0x1D87B00 is TWO
// sections - child0: entries 0..51199 (cap 0xC800, hint [0x1F3BB60]), child1: entries
// 51200..153599 (cap 0x25800, hint [0x1F3BB68]). Both allocators scan FORWARD from
// their hint and never wrap, so freed entries below the hint are invisible and the
// sections exhaust after a few rounds ("exceeded maximum number of child0/child1
// script variables"). A full pool reset is impossible (stock script labels live in
// the pools from boot - "Could not find label in script" crash), but a HINT REWIND
// is safe: the rewind target is found with the allocator's OWN free test
// (byte+6 == 0x18), so only genuinely free slots become reachable again. The old
// mono-crash rewind used a wrong test (u16==0 matched live entries) - this one is
// the engine's own criterion. TEKNO_NO_HINTREWIND=1 disables.
static void VarPoolHintRewind(void)
{
	DWORD h0 = *(DWORD*)(ULONG_PTR)0x1F3BB60, h1 = *(DWORD*)(ULONG_PTR)0x1F3BB68;
	BYTE* base = (BYTE*)(ULONG_PTR)0x1D87B00;
	if (h0 > 0xB000)   // ~88% of the 51200 child0 section
	{
		DWORD f = 0;
		__try {
			for (DWORD i = 1; i < h0 && i < 0xC800; i++) if (base[i * 16 + 6] == 0x18) { f = i; break; }
		} __except (EXCEPTION_EXECUTE_HANDLER) { return; }
		if (f && f < h0) { *(DWORD*)(ULONG_PTR)0x1F3BB60 = f; Log("varpool: REWIND child0 hint %08X -> %d (byte6==0x18 verified)", h0, f); }
		else Log("varpool: child0 near cap, no free entries below the hint - genuinely full");
	}
	if (h1 > 0x24000)   // ~88% of the 102400 child1 section (cap 153600)
	{
		DWORD f = 0;
		__try {
			for (DWORD i = 0xC800; i < h1 && i < 0x25800; i++) if (base[i * 16 + 6] == 0x18) { f = i; break; }
		} __except (EXCEPTION_EXECUTE_HANDLER) { return; }
		if (f && f < h1) { *(DWORD*)(ULONG_PTR)0x1F3BB68 = f; Log("varpool: REWIND child1 hint %08X -> %d (byte6==0x18 verified)", h1, f); }
		else Log("varpool: child1 near cap, no free entries below the hint - genuinely full");
	}
}

static DWORD WINAPI HookTeknoThread(LPVOID param)
{
    (void)param;
    LogStartWriter();   // the async log writer: started here, never from DllMain (see hook_core.h LogRaw)
#ifndef TEKNO_NO_BOTS
    // The engine fills the GSC builtin table during startup (FUN_004A2DA0), i.e. AFTER DllMain, and
    // REBUILDS it on every FastFile load - at any minute of the server's life, not just the first
    // ten. The old poll gave up after ~10 min (a later map load wiped slot 331 for good). Since
    // every write is now conditional (only when the slot differs), polling forever at 5 s costs
    // three compares per wake - and the per-frame SV_BotUsercmd check covers the gap (hardening R2).
    int tight = 0;
    for (;;)
    {
        HMODULE m = GetModuleHandleA("TeknoMW3S.dll");
        if (m) { static int r1 = -1; if (r1 < 0) { r1 = InstallAddTestClientHook(); Log("addtestclient: slot -> %p (pass 1)", (void*)(ULONG_PTR)r1); } InstallBotCmd(); }
		static DWORD telemTick = 0;
		if ((telemTick++ % 6) == 1) { VarPoolHintRewind(); Log("varpool: hdr %08X %08X", *(DWORD*)(ULONG_PTR)0x1F3BB60, *(DWORD*)(ULONG_PTR)0x1F3BB68); }   // REAL hints + auto-rewind near the cap
        Sleep(tight < 10 ? 200 : 5000);   // tight first two seconds, then every 5 s forever
        if (tight < 100000) tight++;
    }
#else
    // release (TEKNO_NO_BOTS): no bot hooks; just wait out the startup so the "TeknoMW3S.dll never
    // appeared" note below is meaningful (the dll loads within the first seconds)
    for (int k = 0; k < 30; k++) { Sleep(1000); if (GetModuleHandleA("TeknoMW3S.dll")) break; }
#endif
    if (!GetModuleHandleA("TeknoMW3S.dll")) Log("tekno: TeknoMW3S.dll never appeared in this process");
    return 0;
}

static D3D9CreateFn g_realCreate = NULL;

// The hook needs no log path from the outside when it is this early; use a
// fixed file next to the executable.
void InstallEntryHook(void);
void InstallObjDump(int enabled);
static int g_slotDump = 0;
// TeknoGSC entry hook: installed once the engine is up. The hook site runs at every map load
// (server frame init), so the first one to go through it is the next map / map_restart.
static DWORD WINAPI SlotDumpThread(LPVOID p)
{
    (void)p; Sleep(15000);   // after "Server started": every stock header is valid by then
    SlotDump(1); return 0;
}

static void EarlyInstall(void)
{
    g_heap = GetProcessHeap();
    InitializeCriticalSection(&g_lock);

    char exeDir[MAX_PATH]; GetModuleFileNameA(NULL, exeDir, MAX_PATH);
    char* slash = strrchr(exeDir, '\\'); if (slash) *slash = 0;
    _snprintf(g_root, MAX_PATH - 1, "%s\\custom_scripts", exeDir);
    _snprintf(g_stockDir, MAX_PATH - 1, "%s\\stock", g_root);   // stock .gscbin for #include
    _snprintf(g_cacheDir, MAX_PATH - 1, "%s\\.cache", g_root);   // compiled pairs, rewritten on every map load
    CreateDirectoryA(g_cacheDir, NULL);
    g_hotCompile = HotCompile;   // TeknoGSC: compile .gsc sources on first fetch
    {   // gsc_slotdump 1: print the stock slot of every gametype once the engine can answer (read-only)
        char cfg[MAX_PATH]; _snprintf(cfg, sizeof(cfg) - 1, "%s\\admin\\Server.cfg", exeDir);
        HANDLE hc = CreateFileA(cfg, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
        if (hc != INVALID_HANDLE_VALUE) { char b[8192]; DWORD n = 0; ReadFile(hc, b, sizeof(b) - 1, &n, NULL); CloseHandle(hc); b[n] = 0;
            if (strstr(b, "gsc_slotdump") && strstr(strstr(b, "gsc_slotdump"), "1")) g_slotDump = 1; }
    }
    char logPath[MAX_PATH]; _snprintf(logPath, MAX_PATH - 1, "%s\\gsc_hook.log", exeDir);
    // rotate: an append-only log that reached 64 MB becomes gsc_hook.old.log (a 2 GB log made a
    // user report "the server does not start"). Checked once at startup, before the handle is opened.
    {   WIN32_FILE_ATTRIBUTE_DATA fa;
        if (GetFileAttributesExA(logPath, GetFileExInfoStandard, &fa) && fa.nFileSizeHigh == 0 && fa.nFileSizeLow > (64u << 20))
        {   char oldPath[MAX_PATH]; _snprintf(oldPath, sizeof(oldPath) - 1, "%s\\gsc_hook.old.log", exeDir);
            DeleteFileA(oldPath); MoveFileA(logPath, oldPath); }
    }
    g_log = CreateFileA(logPath, FILE_APPEND_DATA, FILE_SHARE_READ, NULL, OPEN_ALWAYS, 0, NULL);

    // ---- hardening R1: binary gate. The loader is hardwired to iw5mp_server.exe 1.4.382 (absolute
    // VAs, builtin-table slots, struct offsets with no runtime check). On any other build: marker
    // file + nothing installed (vanilla server). TEKNO_ALLOW_UNVERIFIED=1 overrides the CRC tier only.
    if (!BinaryGateVerify())
    {
        BinaryGateWriteMarker("TeknoGSC: this iw5mp_server.exe does not match the verified 1.4.382 build "
                              "(see gsc_hook.log). Hooks NOT installed - the server runs vanilla. "
                              "Set TEKNO_ALLOW_UNVERIFIED=1 in the environment to override at your own risk.");
        Log("early: hooks NOT installed (binary gate) - vanilla server");
        return;
    }

    // Install is defined in gsc_hook.c; to keep this proxy self-contained we
    // re-implement the (identical) two detours here.
    BYTE* base = (BYTE*)GetModuleHandleA(NULL);
    LONG_PTR preferred = 0x400000;
    BYTE* callSite = base + (0x4DE8DE - preferred);
    BYTE* origFn   = base + (0x455860 - preferred);
    BYTE* readySite = base + (0x4DE8E8 - preferred);
    BYTE* readyFn   = base + (0x455A40 - preferred);

    if (callSite[0] != 0xE8 || (callSite + 5 + *(LONG*)(callSite + 1)) != origFn) {
        Log("early: find call site not at expected state"); return;
    }
    g_orig = (FindAssetFn)origFn;

    // ---- pool extension (TEKNO_POOLEXT, default ON; =0 disables): the engine's script-variable
    // child1 region [0xC800..0x19000) exhausts at 13+ bots during rotation spawn storms
    // ("exceeded maximum number of child1 script variables" -> waittill fails -> hot
    // for(;;)-driver spins -> mono GameLogger crash). The .data section is 97 MB, and the
    // 64 KB right past the pool end is zero at install time. Extend region1 to 0x10000
    // entries (+59136 free nodes): one immediate in the pool init at 0x4d8826.
    {
        char v[8]; DWORD nv = GetEnvironmentVariableA("TEKNO_POOLEXT", v, sizeof(v) - 1);
        int disabled = (nv > 0 && nv < sizeof(v) && v[0] == '0');
        BYTE* imm = base + (0x4D8826 - preferred);          // imm32 of 'mov ecx, 0x19000'
        const BYTE expect[4] = { 0x00, 0x90, 0x01, 0x00 };
        const BYTE* winLo = (const BYTE*)(ULONG_PTR)0x01E77B00;   // past the current pool end
        const BYTE* winHi = (const BYTE*)(ULONG_PTR)0x01E87B00;   // + 64 KB
        int zeroOk = 1;
        for (const BYTE* p = winLo; p < winHi; p += 4096)
            if (p[0] | p[1] | p[2] | p[3] | p[2047]) { zeroOk = 0; break; }
        if (disabled) Log("poolext: disabled by TEKNO_POOLEXT=0");
        else if (memcmp(imm, expect, 4) != 0) Log("poolext: init bytes mismatch (%02X%02X%02X%02X) - skipped", imm[0], imm[1], imm[2], imm[3]);
        else if (!zeroOk) Log("poolext: extension window 0x1E77B00..0x1E87B00 not zero - skipped (safety)");
        else {
            DWORD opv; VirtualProtect(imm, 4, PAGE_EXECUTE_READWRITE, &opv);
            imm[0] = 0x00; imm[1] = 0x00; imm[2] = 0x01; imm[3] = 0x00;   // 0x19000 -> 0x10000
            VirtualProtect(imm, 4, opv, &opv);
            Log("poolext: child1 region 0xC800..0x19000 -> 0xC800..0x10000 (+59136 nodes) - pool exhaustion headroom for 13+ bots");
        }
    }
    // No ReadyHook here: with the detour installed before the first load, the
    // engine allocates the asset itself and we patch it in place afterwards, so
    // the engine's own ready-state bookkeeping stays untouched. (The late-bound
    // gsc_hook.dll path needed ReadyHook only because it ran after the fact.)
    // ReadyHook now only answers for brand-new assets (g_readyIsNew); stock overrides
    // keep the engine's own ready-state, so this detour is safe to install early.
    if (readySite[0] == 0xE8 && (readySite + 5 + *(LONG*)(readySite + 1)) == readyFn) {
        g_origReady = (AssetLoadingFn)readyFn;
        WriteJump(readySite, (void*)ReadyHook);
        Log("ready-hook: site %p -> %p", readySite, ReadyHook);
    }

    // Third detour: DB_ReadRawFile, called right after the lookup with the engine's
    // rawfile struct. This is where the script bytes are actually produced, so this
    // is where the override is delivered (the header itself stays engine-owned).
    BYTE* readSite = base + (0x4DE92B - preferred);
    BYTE* readFn   = base + (0x4589D0 - preferred);
    if (readSite[0] == 0xE8 && (readSite + 5 + *(LONG*)(readSite + 1)) == readFn) {
        g_origReadRaw = (ReadRawFileFn)readFn;
        WriteJump(readSite, (void*)ReadRawFileHook);
        Log("read-hook: site %p -> %p", readSite, ReadRawFileHook);
    } else {
        Log("read-hook: site not at expected state (%02X)", readSite[0]);
    }
    InstallLoadScriptHook(base, preferred);
    InstallEntryHook();   // TeknoGSC: the server-frame init site, before any map load can reach it
    InstallCrashCatch();
    InstallConLog(); ConLog_Enable(1); InstallFarLog(); InstallComErrorLog(); InstallScrErrorLog(); InstallSysErrorLog(); InstallFixupFix(); SoftenDeferredImportFatal();

#ifndef TEKNO_NO_BOTS
    InstallBotCmd();
#endif
    InstallExitLog();
    if (GetEnvironmentVariableA("GSC_HOOK_DUMP", NULL, 0) > 0) { InstallStockDump(); }
    // hardening R5: the memcpy NULL-guard is a live-proven workaround (bot netchan) and stays on;
    // its readable-scan is opt-in via TEKNO_MEMDIAG=1 (the VirtualQuery per copy costs frames)
    InstallMemDiag();
    // GSC_ROT_FIX=0 in the environment puts HookFindAsset back on its pre-rotation behaviour (a script built on
    // an earlier map is answered with its bare header) - diagnosis only, see "map rotation" in hook_core.h.
    { char v[8]; DWORD nv = GetEnvironmentVariableA("GSC_ROT_FIX", v, sizeof(v) - 1); if (nv > 0 && nv < sizeof(v)) { v[nv] = 0; g_rotFix = atoi(v) != 0; } }
    // hang watchdog: a map load that stops making progress gets every thread's EIP written to the log
    { char v[8]; DWORD nv = GetEnvironmentVariableA("GSC_HANGWATCH", v, sizeof(v) - 1); if (!(nv > 0 && nv < sizeof(v) && v[0] == '0')) { HANDLE ht = CreateThread(NULL, 0, HangWatchThread, NULL, 0, NULL); if (ht) CloseHandle(ht); } else Log("hang watchdog OFF (GSC_HANGWATCH=0)"); }
    // hangwatch2: RUNTIME freeze detector (skill-7 hang): svs.time silence -> thread EIP + GSC VM
    // state dump into gsc_hook.hangdump.log (private handle, never the shared log locks)
    { extern void InstallHangWatch2(void); InstallHangWatch2(); }
    Log("rotation: re-delivery of built scripts on a map change %s; hang watchdog started", g_rotFix ? "ON" : "OFF (GSC_ROT_FIX=0)");
    // (diagnostic detours on SV_ClientBegin/SV_ClientEnterWorld removed - they altered the
    // engine's frame path and crashed real clients): why bot slots never activate
    // TeknoMW3S.dll loads after us; poll for it briefly and hook GI_AddTestClient.
    CreateThread(NULL, 0, HookTeknoThread, NULL, 0, NULL);
    WriteJump(callSite, (void*)HookFindAsset);
    Log("early: hooks installed (find %p, ready %p, root=%s)", callSite, readySite, g_root);
    if (g_slotDump) CreateThread(NULL, 0, SlotDumpThread, NULL, 0, NULL);
    InstallObjDump(strstr(GetCommandLineA(), "-gsc_objdump") != NULL || GetEnvironmentVariableA("GSC_OBJDUMP", NULL, 0) > 0);
}

__declspec(dllexport) void* WINAPI Direct3DCreate9(UINT sdkVersion)
{
    if (!g_realD3d9) {
        char sysPath[MAX_PATH];
        GetSystemDirectoryA(sysPath, MAX_PATH);
        strcat(sysPath, "\\d3d9.dll");
        g_realD3d9 = LoadLibraryA(sysPath);
        if (g_realD3d9) g_realCreate = (D3D9CreateFn)GetProcAddress(g_realD3d9, "Direct3DCreate9");
    }
    return g_realCreate ? g_realCreate(sdkVersion) : NULL;
}

BOOL APIENTRY DllMain(HMODULE h, DWORD reason, LPVOID r)
{
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(h);
        // Only the dedicated server gets the detours. The game client (iw5mp.exe) shares
        // the folder and also loads this proxy for its d3d9 import; for it we must stay
        // a pure pass-through, otherwise the server-specific call sites are garbage.
        char exeName[MAX_PATH]; GetModuleFileNameA(NULL, exeName, MAX_PATH);
        char* leaf = strrchr(exeName, '\\'); leaf = leaf ? leaf + 1 : exeName;
        if (_stricmp(leaf, "iw5mp_server.exe") == 0)
            EarlyInstall();
    }
    if (reason == DLL_PROCESS_DETACH && g_log != INVALID_HANDLE_VALUE) { LogFlush(); CloseHandle(g_log); g_log = INVALID_HANDLE_VALUE; }
    return TRUE;
}


extern int HotTokenName(unsigned long id, char* out, int outLen);
unsigned BwFuncAddrForPub(int scriptObj, int nameId)
{
    static char sn[96], fn[96];
    if (!HotTokenName((unsigned long)scriptObj, sn, sizeof(sn))) return 0;
    if (!HotTokenName((unsigned long)nameId, fn, sizeof(fn))) return 0;
    return BwFuncAddrFor(sn, fn);
}
