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

static void DisasmCore(void)
{
    auto ctx = (xsk::gsc::iw5_pc::context*)g_disCtx;
    auto a = ctx->disassembler().disassemble(g_disCode, (size_t)g_disCodeLen, g_disStack, (size_t)g_disStackLen);
    g_disOut = a.release();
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
        char line[96];
        _snprintf(line, sizeof(line) - 1, "hotdisasm: FAULT code=%08X - blob skipped", GetExceptionCode());
        OutputDebugStringA(line);
        g_faultN++;
        *out = nullptr;
        return 0;
    }
}
