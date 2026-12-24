// crashcatch.c - in-process vectored exception handler: on an access violation / divide error
// write EIP, registers and the stack (with return addresses) to the hook log, then exit.
// Runs inside the 32-bit server, so no WOW64 debugger plumbing is needed.
#include <windows.h>
#include <stdio.h>
#include "hook_core.h"

static void RawCrashWrite(const char* fmt, ...)
{
    // VEH-safe: no critical section, no async ring, no Log() - direct append, CRT formatter only
    // (the crashed thread may be holding g_logLock; Log() here would deadlock or drop the line)
    if (!g_log || g_log == INVALID_HANDLE_VALUE) return;
    static char buf[512];
    va_list ap; va_start(ap, fmt);
    int n = _vsnprintf(buf, sizeof(buf) - 2, fmt, ap);
    va_end(ap);
    if (n < 0) return;
    buf[n++] = 13; buf[n++] = 10;   // CR LF
    DWORD w; SetFilePointer(g_log, 0, NULL, FILE_END); WriteFile(g_log, buf, n, &w, NULL);
    FlushFileBuffers(g_log);
}

static void LogCrash(PEXCEPTION_POINTERS ep, const char* tag)
{
    CONTEXT* c = ep->ContextRecord;
    DWORD code = ep->ExceptionRecord->ExceptionCode;
    ULONG_PTR bad = ep->ExceptionRecord->NumberParameters >= 2 ? (ULONG_PTR)ep->ExceptionRecord->ExceptionInformation[1] : 0;
    DWORD kind = ep->ExceptionRecord->NumberParameters >= 1 ? ep->ExceptionRecord->ExceptionInformation[0] : 9;
    Log("%s code=0x%08X eip=0x%08X %s @0x%08X", tag, code, c->Eip,
        kind == 0 ? "read" : kind == 1 ? "write" : kind == 8 ? "exec" : "?", (unsigned)bad);
    RawCrashWrite("%s eax=0x%08X ecx=0x%08X edx=0x%08X ebx=0x%08X esp=0x%08X ebp=0x%08X esi=0x%08X edi=0x%08X",
        tag, c->Eax, c->Ecx, c->Edx, c->Ebx, c->Esp, c->Ebp, c->Esi, c->Edi);

    // walk the stack and print anything that looks like a code address (return addresses)
    DWORD* sp = (DWORD*)c->Esp;
    char line[512]; int n = 0;
    for (int i = 0; i < 96 && (DWORD)sp + i * 4 < 0x001FFFFF; i++)
    {
        DWORD v = sp[i];
        if (v >= 0x00401000 && v < 0x007C0000)
        {
            n += _snprintf(line + n, sizeof(line) - n - 1, "%s0x%08X", n ? " " : "", v);
            if (n > 400) break;
        }
    }
    RawCrashWrite("%s stack code addrs (innermost first): %s", tag, line);

    // module of eip
    HMODULE hm; char mod[MAX_PATH] = "?";
    if (GetModuleHandleEx(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCSTR)c->Eip, &hm) && hm)
        GetModuleFileNameA(hm, mod, MAX_PATH);
    RawCrashWrite("%s module: %s (eip offset 0x%X)", tag, mod, (unsigned)(c->Eip - (DWORD)hm));
    // full-memory minidump: the ground truth for post-mortem analysis (who stomped what)
    {
        typedef BOOL (WINAPI *MdwFn)(HANDLE, DWORD, HANDLE, int, void*, void*, void*);
        HMODULE dh = LoadLibraryA("dbghelp.dll");
        MdwFn mdw = dh ? (MdwFn)GetProcAddress(dh, "MiniDumpWriteDump") : NULL;
        if (mdw)
        {
            char exeDir2[MAX_PATH]; GetModuleFileNameA(NULL, exeDir2, MAX_PATH);
            char* sl2 = strrchr(exeDir2, '\\'); if (sl2) *sl2 = 0;
            static int dumpN = 0; char dmpPath[MAX_PATH];
            _snprintf(dmpPath, sizeof(dmpPath) - 1, "%s\\crash_%d.dmp", exeDir2, ++dumpN);
            HANDLE df = CreateFileA(dmpPath, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
            if (df != INVALID_HANDLE_VALUE)
            {
                struct { DWORD ThreadId; PEXCEPTION_POINTERS ExceptionPointers; BOOL ClientPointers; } mei;
                mei.ThreadId = GetCurrentThreadId(); mei.ExceptionPointers = ep; mei.ClientPointers = FALSE;
                // MiniDumpWithFullMemory = 0x2 (+ handle data 0x4)
                BOOL ok = mdw(GetCurrentProcess(), GetCurrentProcessId(), df, 0x2 | 0x4, &mei, NULL, NULL);
                CloseHandle(df);
                RawCrashWrite("%s minidump: %s (%s)", tag, dmpPath, ok ? "ok" : "failed");
            }
            if (dh) FreeLibrary(dh);
        }
    }
    if (g_log && g_log != INVALID_HANDLE_VALUE) FlushFileBuffers(g_log);
}

static HMODULE g_selfModule = NULL;

static LONG WINAPI VehHandler(PEXCEPTION_POINTERS ep)
{
    DWORD code = ep->ExceptionRecord->ExceptionCode;
    if (code != EXCEPTION_ACCESS_VIOLATION && code != EXCEPTION_INT_DIVIDE_BY_ZERO && code != EXCEPTION_PRIV_INSTRUCTION && code != EXCEPTION_STACK_OVERFLOW)
        return EXCEPTION_CONTINUE_SEARCH;

    CONTEXT* c = ep->ContextRecord;
    // skip ALL dump noise for faults inside OUR OWN dll: the loader's probe reads (hangwatch2,
    // stockdump, fixupfix...) fault first-chance BY DESIGN and their __try swallows them - the
    // GSCVM dump here would only lie (it names whatever script was last started, not our probe).
    if (g_selfModule && (ULONG_PTR)c->Eip >= (ULONG_PTR)g_selfModule && (ULONG_PTR)c->Eip < (ULONG_PTR)g_selfModule + 0x100000)
        return EXCEPTION_CONTINUE_SEARCH;
    // iw5bw-port diagnosis: dump the GSC VM state (which script/function was executing) + THE FAULT
    // ITSELF (code/eip/regs, capped): the skill-7 freeze = a fault LOOP - every dumped exception that
    // does NOT terminate takes the our-module branch below, so the faulting eip is inside d3d9.dll;
    // the map file decodes it to the exact loader function.
    {
        static LONG faultN = 0;
        LONG fn = InterlockedIncrement(&faultN);
        DWORD* gsc_sid = (DWORD*)0x01F17B14;
        DWORD* gsc_fid = (DWORD*)0x01F17B10;
        DWORD* gsc_cur = (DWORD*)0x01F3E3DC;
        __try { RawCrashWrite("FAULT#%ld code=0x%08X eip=0x%08X (d3d9+%lX) %s @0x%08X | eax=%08X ebx=%08X ecx=%08X edx=%08X esi=%08X edi=%08X esp=%08X ebp=%08X",
                              fn, code, c->Eip, g_selfModule ? (unsigned long)(c->Eip - (ULONG_PTR)g_selfModule) : 0,
                              ep->ExceptionRecord->NumberParameters >= 1 ? (ep->ExceptionRecord->ExceptionInformation[0] == 0 ? "read" : ep->ExceptionRecord->ExceptionInformation[0] == 1 ? "write" : ep->ExceptionRecord->ExceptionInformation[0] == 8 ? "exec" : "?") : "?",
                              ep->ExceptionRecord->NumberParameters >= 2 ? (ULONG_PTR)ep->ExceptionRecord->ExceptionInformation[1] : 0,
                              c->Eax, c->Ebx, c->Ecx, c->Edx, c->Esi, c->Edi, c->Esp, c->Ebp); }
        __except (EXCEPTION_EXECUTE_HANDLER) { }
        __try { RawCrashWrite("GSCVM state: scriptId=0x%X funcId=0x%X codecur=0x%08X",
                              *gsc_sid, *gsc_fid, *gsc_cur); }
        __except (EXCEPTION_EXECUTE_HANDLER) { }
        if (fn <= 2 || (fn % 16) == 1)
        { extern void FarLogDumpRing(void); __try { FarLogDumpRing(); } __except (EXCEPTION_EXECUTE_HANDLER) { } }
    }
    // first-chance AV inside OUR OWN d3d9.dll: let SEH (__try) handle it.
    // BUGFIX: the old check did GetModuleHandleEx(EIP) and tested [module, module+0x100000) -
    // for a fault inside the EXE that returned the exe base 0x400000, and 0x400000..0x500000
    // covers the engine's first .text megabyte (the whole script VM, 0x4DECxx crashes!): every
    // such AV was silently skipped, never logged, never dumped. Compare against OUR module only.
    if (ep->ExceptionRecord->ExceptionFlags == 0 && g_selfModule &&
        (ULONG_PTR)c->Eip >= (ULONG_PTR)g_selfModule && (ULONG_PTR)c->Eip < (ULONG_PTR)g_selfModule + 0x100000) return EXCEPTION_CONTINUE_SEARCH;
    // Stack overflow: there is no room for formatting below. Use a static buffer + WriteFile only.
    static char so[160];
    if (code == EXCEPTION_STACK_OVERFLOW)
    {
        int n = _snprintf(so, sizeof(so) - 1, "CRASH STACK_OVERFLOW eip=0x%08X esi=0x%08X edi=0x%08X esp=0x%08X\r\n", c->Eip, c->Esi, c->Edi, c->Esp);
        if (g_log && g_log != INVALID_HANDLE_VALUE) { DWORD w; WriteFile(g_log, so, n, &w, NULL); FlushFileBuffers(g_log); }
        TerminateProcess(GetCurrentProcess(), 2);
    }
    LogCrash(ep, "CRASH");
    // hardening R5: the VEH sees FIRST-chance exceptions - a TerminateProcess here preempts the
    // engine's own SEH recovery paths (fastfile streaming). Default (kept): terminate, because an
    // unhandled AV otherwise leaves the documented "alive but dead" zombie (log frozen, process
    // up, no game). GSC_CRASH_CONTINUE=1 hands it back to the engine instead (diagnosis only).
    if (GetEnvironmentVariableA("GSC_CRASH_CONTINUE", NULL, 0) > 0)
    {
        RawCrashWrite("CRASH: GSC_CRASH_CONTINUE=1 -> handing the exception back to the engine");
        return EXCEPTION_CONTINUE_SEARCH;
    }
    TerminateProcess(GetCurrentProcess(), 1);
    return EXCEPTION_CONTINUE_SEARCH;
}

void InstallCrashCatch(void)
{
    ULONG g = 64 * 1024; SetThreadStackGuarantee(&g);   // reserve room for the handler on overflow
    GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCSTR)&InstallCrashCatch, &g_selfModule);
    AddVectoredExceptionHandler(1, VehHandler);
    Log("crashcatch: VEH installed (self module %p)", (void*)g_selfModule);
}
