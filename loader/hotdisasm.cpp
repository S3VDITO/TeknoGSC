// hotdisasm.cpp - iw5bw-port: an SEH-guarded wrapper around the xsk disassembler.
// The disassembler faults on some loader-built blobs (bot_internal); an unhandled AV inside
// our own module is silently skipped by the crashcatch VEH and kills the process. This file
// is compiled with /EHa so __except catches it and HotCompile degrades gracefully (no
// sidecar -> the script keeps the engine's deferred resolution path).
#include <windows.h>
#include "xsk/stdinc.hpp"
#include "xsk/gsc/context.hpp"
#include "xsk/gsc/engine/iw5_pc.hpp"

static void* g_disCtx = nullptr;
static const unsigned char* g_disCode = nullptr;
static unsigned long g_disCodeLen = 0;
static const unsigned char* g_disStack = nullptr;
static unsigned long g_disStackLen = 0;
static void* g_disOut = nullptr;
static unsigned g_faultN = 0;

static unsigned g_faultEip = 0, g_faultCode = 0;
static void* DisasmDo(void* ctxp)   // the C++ work (may fault; the leaks on the fault are per-script and fine)
{
    xsk::gsc::iw5_pc::context* ctx = (xsk::gsc::iw5_pc::context*)ctxp;
    xsk::gsc::assembly::ptr a = ctx->disassembler().disassemble(g_disCode, (size_t)g_disCodeLen, g_disStack, (size_t)g_disStackLen);
    return a.release();
}
static void DisasmInner(void* ctxp)
{
    __try
    {
        g_disOut = DisasmDo(ctxp);
    }
    __except (g_faultEip = (unsigned)(ULONG_PTR)GetExceptionInformation()->ExceptionRecord->ExceptionAddress,
              g_faultCode = GetExceptionInformation()->ExceptionRecord->ExceptionCode,
              EXCEPTION_EXECUTE_HANDLER)
    {
        g_disOut = nullptr;
    }
}
static void DisasmCore(void)
{
    DisasmInner(g_disCtx);
}

// returns 1 = ok (out = the assembly::ptr), 0 = faulted/unavailable
extern "C" unsigned HotDisasmFaults(void) { return g_faultN; }
extern "C" int HotDisasmSEH(void* ctxp, const unsigned char* code, unsigned long codeLen,
                            const unsigned char* stack, unsigned long stackLen, void** out)
{
    g_disCtx = ctxp; g_disCode = code; g_disCodeLen = codeLen;
    g_disStack = stack; g_disStackLen = stackLen; g_disOut = nullptr;
    __try
    {
        DisasmCore();
        *out = g_disOut;
        return *out ? 1 : 0;
    }
    __except (EXCEPTION_EXECUTE_HANDLER)
    {
        char line[128];
        _snprintf(line, sizeof(line) - 1, "hotdisasm: FAULT code=%08X eip=%08X (blob skipped)", g_faultCode, g_faultEip);
        OutputDebugStringA(line);
        g_faultN++;
        *out = nullptr;
        return 0;
    }
}
