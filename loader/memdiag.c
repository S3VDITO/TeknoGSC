// memdiag.c - guard around Com_Memcpy to catch the NULL/garbage copy that crashes the bot path.
#include <windows.h>
#include <stdio.h>
#include "hook_core.h"

#define COM_MEMCPY 0x5185C0
typedef void (__cdecl *MemcpyFn)(void* dst, const void* src, size_t n);
static BYTE g_stub[32];
static LONG g_badCount = 0;
static int g_verbose = 0;

static void __cdecl MemcpyHook(void* dst, const void* src, size_t n)
{
    if (n > 0 && (dst == NULL || src == NULL))
    {
        void* ret = _ReturnAddress();
        if (InterlockedIncrement(&g_badCount) <= 8)
            Log("Com_Memcpy BAD caller=%p dst=%p src=%p n=%u -> SKIPPED", ret, dst, src, (unsigned)n);
        return;   // the bot's netchan has no message buffer; there is nothing sensible to copy
                 // (LIVE-PROVEN WORKAROUND, not a diagnostic - always on; hardening R5)
    }
    else if (g_verbose)   // VirtualQuery on EVERY engine memcpy is real per-frame overhead:
    {                     // readable-scan only with TEKNO_MEMDIAG=1 (hardening R5)
        MEMORY_BASIC_INFORMATION m1, m2;
        if (!VirtualQuery(dst, &m1, sizeof(m1)) || m1.State != MEM_COMMIT || !VirtualQuery(src, &m2, sizeof(m2)) || m2.State != MEM_COMMIT)
            Log("Com_Memcpy UNCOMMITTED: dst=%p src=%p n=%u", dst, src, (unsigned)n);
    }
    ((MemcpyFn)g_stub)(dst, src, n);
}

void InstallMemDiag(void)
{
    BYTE* fn = (BYTE*)COM_MEMCPY;
    static const BYTE EXPECT[] = { 0x55, 0x8B, 0xEC, 0x53, 0x56, 0x57, 0x8B, 0x5D, 0x0C };
    if (memcmp(fn, EXPECT, sizeof(EXPECT)) != 0) { Log("memdiag: Com_Memcpy prologue mismatch - hook NOT installed"); return; }
    g_verbose = GetEnvironmentVariableA("TEKNO_MEMDIAG", NULL, 0) > 0;   // hardening R5: readable-scan is opt-in
    static const int PROLOGUE = 9;
    memcpy(g_stub, fn, PROLOGUE);
    g_stub[PROLOGUE] = 0xE9;
    *(LONG*)(g_stub + PROLOGUE + 1) = (LONG)((LONG_PTR)(fn + PROLOGUE) - (LONG_PTR)(g_stub + PROLOGUE + 5));
    DWORD op; VirtualProtect(g_stub, sizeof(g_stub), PAGE_EXECUTE_READWRITE, &op);
    VirtualProtect(fn, PROLOGUE, PAGE_EXECUTE_READWRITE, &op);
    fn[0] = 0xE9;
    *(LONG*)(fn + 1) = (LONG)((LONG_PTR)(void*)MemcpyHook - (LONG_PTR)(fn + 5));
    memset(fn + 5, 0x90, PROLOGUE - 5);
    VirtualProtect(fn, PROLOGUE, op, &op);
    Log("memdiag: Com_Memcpy guard installed");
}
