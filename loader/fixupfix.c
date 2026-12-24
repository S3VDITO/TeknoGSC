// fixupfix.c - Scr_FixupFarCalls (FUN_004D6950)(int* codeptrFix, char flag).
// Ghidra: it walks the script object's imported functions and, for each, patches the 3-byte
// far-call operand with (func - site)*4. When codeptrFix[1] == 0 (the script has no code base to
// fix up against) it raises Scr_Error("unknown function") at 0x4D69EE/0x4D6A05 BEFORE looking at
// anything else. Brand-new scripts loaded from custom_scripts/ are linked through this path with
// codeptrFix[1] == 0 (the engine only fills that for FastFile scripts), so every NEW script turned
// the next stock script's fixup pass into a fatal error. Hook: if codeptrFix[1] == 0 -> return 0
// quietly (nothing to patch); otherwise run the original.
#include <windows.h>
#include <stdio.h>
#include "hook_core.h"

#define SCR_FIXUP 0x4D6950
typedef int (__cdecl *FixupFn)(int* codeptrFix, char flag);
static BYTE g_stub[32];
static LONG g_skipped = 0;

static int __cdecl FixupHook(int* codeptrFix, char flag)
{
    if (!codeptrFix || codeptrFix[1] == 0)
    {
        if (InterlockedIncrement(&g_skipped) < 10) Log("fixup: skipped (no code base) codeptrFix=%p flag=%d", codeptrFix, flag);
        return 0;
    }
    return ((FixupFn)g_stub)(codeptrFix, flag);
}



// (the pair-lookup placeholder guard moved into hook_core.h, same TU as g_templateHeader)

// ---- iw5bw-port: soften the deferred-import fatal (FUN_004d6800) ------------------------
// The deferred far-call resolver raises a FATAL Com_Error("unknown function") at 0x4d6858 when
// the imported function's canonical name string is missing in the caller's table (the normal
// case for loader-built scripts). Overwrite the fatal branch (jnz + the push/push/call) with a
// clean epilogue: the site stays UNPATCHED and the VM resolves it by name at execution time.
// (bw36: this got "Scripts initialized successfully"; bw52: stable boot + late VM ghost -
// the remaining blocker, see the handoff.)
void SoftenDeferredImportFatal(void)
{
    // CRITICAL: the `jnz patch_path` at 0x4D6856 MUST stay intact - it is the NORMAL
    // (string-found) patch path! Overwriting it (the earlier soften versions) left EVERY site
    // unpatched. Only the fatal fall-through (push "unknown function"; push 1; call Com_Error =
    // 12 bytes) is replaced with a clean epilogue (pop edi; pop esi; add esp,0x18; ret).
    BYTE* site = (BYTE*)0x4D6856;
    if (site[0] != 0x75 || site[1] != 0x0F) { Log("soften: 0x4D6856 bytes %02X %02X unexpected - NOT patched", site[0], site[1]); return; }
    static const BYTE EXPECT_TAIL[] = { 0x68, 0x3C, 0x5A, 0x6F, 0x00, 0x6A, 0x01 };   // push 0x6F5A3C; push 1
    if (memcmp(site + 2, EXPECT_TAIL, sizeof(EXPECT_TAIL)) != 0) { Log("soften: 0x4D6858 tail mismatch - NOT patched"); return; }
    static const BYTE REPL[12] = { 0x5F, 0x5E, 0x83, 0xC4, 0x18, 0xC3,
        0x90, 0x90, 0x90, 0x90, 0x90, 0x90 };
    DWORD op; VirtualProtect(site + 2, sizeof(REPL), PAGE_EXECUTE_READWRITE, &op);
    memcpy(site + 2, REPL, sizeof(REPL));
    VirtualProtect(site + 2, sizeof(REPL), op, &op);
    Log("soften: 0x4D6858 fatal 'unknown function' -> clean return (the normal patch path intact)");
}

void InstallFixupFix(void)
{
    BYTE* fn = (BYTE*)SCR_FIXUP;
    { static const BYTE EXPECT[] = { 0x83, 0xEC, 0x08, 0x55, 0x8B, 0x6C, 0x24, 0x10 };
      if (memcmp(fn, EXPECT, sizeof(EXPECT)) != 0) { Log("fixup: Scr_FixupFarCalls prologue mismatch - hook NOT installed"); return; } }
    static const int PROLOGUE = 8;   // 83 EC 08 | 55 | 8B 6C 24 10
    memcpy(g_stub, fn, PROLOGUE);
    g_stub[PROLOGUE] = 0xE9;
    *(LONG*)(g_stub + PROLOGUE + 1) = (LONG)((LONG_PTR)(fn + PROLOGUE) - (LONG_PTR)(g_stub + PROLOGUE + 5));
    DWORD op; VirtualProtect(g_stub, sizeof(g_stub), PAGE_EXECUTE_READWRITE, &op);
    VirtualProtect(fn, PROLOGUE, PAGE_EXECUTE_READWRITE, &op);
    fn[0] = 0xE9;
    *(LONG*)(fn + 1) = (LONG)((LONG_PTR)(void*)FixupHook - (LONG_PTR)(fn + 5));
    memset(fn + 5, 0x90, PROLOGUE - 5);
    VirtualProtect(fn, PROLOGUE, op, &op);
    Log("fixup: Scr_FixupFarCalls hooked");
}
