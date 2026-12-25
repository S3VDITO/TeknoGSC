// nomono.c - TEKNO_NOMONO=1: disable the Tekno InfinityScript/mono user-script layer
// from inside the loader, without touching any file on disk.
//
// Why: InfinityScript (the custom TeknoMW3S.dll-embedded build with GameLogger) is the
// prime suspect for the script-variable pool starvation ("exceeded maximum number of
// parent/child1 script variables" at 13+ bots): its GSC<->managed bridge pins variable
// nodes across rotations. The pool extension is impossible (the engine packs the pools
// tight: E_max 0x19001, verified), so consumption is the only lever.
//
// How: IAT-hook TeknoMW3S.dll's mono-2.0.dll imports. mono itself boots normally
// (jit/domain real), but the InfinityScript assembly "opens" to a fake handle,
// its image is fake, and every method lookup returns NULL - so TeknoMW3S takes its
// own graceful "SHManager absent" path (verified in the disassembly at 0x1000beeb:
// cmp [ebp-0x30],0 -> flag=0), and the GSC event bridges idle: runtime_invoke -> NULL.
// No Com_Error (that only fires on a NULL assembly - we never return NULL from
// assembly_open), no dialogs, no hangs.
#include "hook_core.h"
#include <windows.h>

extern void Log(const char* fmt, ...);

static int g_nomonoInstalled = 0;

static void* __cdecl Stub_AssemblyOpen(void* domain, const char* name)
{ (void)domain; (void)name; Log("nomono: mono_domain_assembly_open(\"%s\") -> fake handle", name ? name : "?"); return (void*)0x0A000001; }
static void* __cdecl Stub_AssemblyGetImage(void* assembly)
{ (void)assembly; return (void*)0x0A000002; }
static void* __cdecl Stub_SearchInImage(void* desc, void* image)
{ (void)desc; (void)image; return NULL; }
static void* __cdecl Stub_RuntimeInvoke(void* method, void* obj, void** params, void** exc)
{ (void)method; (void)obj; (void)params; (void)exc; return NULL; }
static void* __cdecl Stub_NullRet(void* a) { (void)a; return NULL; }
static void* __cdecl Stub_NullRet2(void* a, void* b) { (void)a; (void)b; return NULL; }
static void* __cdecl Stub_NullRet3(void* a, void* b, void* c, void* d) { (void)a; (void)b; (void)c; (void)d; return NULL; }
static void __cdecl Stub_Void(void* a) { (void)a; }
static void __cdecl Stub_Noop(void) { }
static void* __cdecl Stub_DummyDomain(const char* file, const char* ver)
{ (void)file; (void)ver; Log("nomono: mono_jit_init_version -> fake domain"); return (void*)0x0A000003; }
// RETIRED experiment: returning NULL from assembly_open instead of a fake handle -
// TeknoMW3S has a SECOND fatal on that path ("Could not load the InfinityScript.dll
// assembly.") besides the SHManager-fatal we jnz->jmp'ed, so fake handles stay. The
// runtime mono-thread crash (crash_1.dmp: C0000005 @mono+0xCE588 read @0x14) remains
// an open issue - it needs either a real empty assembly or a deeper mono shutdown.

typedef struct { const char* name; void* stub; } MonoHook;
static const MonoHook g_monoHooks[] = {
    { "mono_domain_assembly_open",       Stub_AssemblyOpen },
    { "mono_assembly_get_image",         Stub_AssemblyGetImage },
    { "mono_method_desc_search_in_image", Stub_SearchInImage },
    { "mono_runtime_invoke",             Stub_RuntimeInvoke },
    { "mono_property_get_get_method",    Stub_NullRet },
    { "mono_class_get_property_from_name", Stub_NullRet2 },
    { "mono_object_get_class",           Stub_NullRet },
    { "mono_object_unbox",               Stub_NullRet },
    { "mono_string_new",                 Stub_NullRet2 },
    { "mono_string_new_utf16",           Stub_NullRet3 },
    { "mono_string_to_utf8",             Stub_NullRet },
    { "mono_string_to_utf16",            Stub_NullRet },
    { "mono_string_length",              Stub_NullRet },
    { "mono_domain_unload",              Stub_Void },
    { "mono_add_internal_call",          Stub_Void },
};

// walk the PE import directory of hMod and re-point every listed mono IAT entry
static int NomonoPatchIat(HMODULE hMod)
{
    BYTE* base = (BYTE*)hMod;
    IMAGE_DOS_HEADER* dos = (IMAGE_DOS_HEADER*)base;
    IMAGE_NT_HEADERS* nt = (IMAGE_NT_HEADERS*)(base + dos->e_lfanew);
    DWORD impRva = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT].VirtualAddress;
    if (!impRva) return 0;
    IMAGE_IMPORT_DESCRIPTOR* desc = (IMAGE_IMPORT_DESCRIPTOR*)(base + impRva);
    int patched = 0;
    for (; desc->Name; desc++)
    {
        const char* dll = (const char*)(base + desc->Name);
        if (_stricmp(dll, "mono-2.0.dll") != 0) continue;
        IMAGE_THUNK_DATA* oft = desc->OriginalFirstThunk ? (IMAGE_THUNK_DATA*)(base + desc->OriginalFirstThunk) : NULL;
        IMAGE_THUNK_DATA* ft = (IMAGE_THUNK_DATA*)(base + desc->FirstThunk);
        for (int i = 0; ft[i].u1.Function; i++)
        {
            const char* fname = "";
            if (oft && oft[i].u1.AddressOfData)
                fname = (const char*)((IMAGE_IMPORT_BY_NAME*)(base + oft[i].u1.AddressOfData))->Name;
            else continue;
            for (unsigned k = 0; k < sizeof(g_monoHooks) / sizeof(g_monoHooks[0]); k++)
            {
                if (_stricmp(fname, g_monoHooks[k].name) == 0)
                {
                    void** slot = (void**)&ft[i].u1.Function;
                    DWORD opv; VirtualProtect(slot, sizeof(void*), PAGE_READWRITE, &opv);
                    *slot = g_monoHooks[k].stub;
                    VirtualProtect(slot, sizeof(void*), opv, &opv);
                    patched++;
                    break;
                }
            }
        }
        break;
    }
    return patched;
}

// Two 1-byte jnz->jmp patches keep the whole no-mono path alive with assembly_open -> NULL:
// 1) SHM_FATAL_RVA 0xC19E: "Could not find one or more InfinityScript.SHManager methods."
//    (the old "map load hang" WAS this fatal: Sys_Error prints, ExitProcess(-1) stalls inside
//    mono cleanup, and the run looks frozen).
// 2) ASM_NULL_RVA 0xBE7C: "Could not load the %s assembly." right after mono_domain_assembly_open.
//    With assembly_open -> NULL the image and every SHManager/GameInterface method resolve to
//    NULL (search_in_image is stubbed), the SHManager check is skipped by patch (1), and mono
//    itself stays booted but completely unused - no fake handles for its GC/finalizer threads
//    to trip over (crash_1.dmp 20:35: C0000005 @mono+0xCE588 read @0x14 was exactly that).
#define SHM_FATAL_RVA 0xC19E   // VA 0x1000C19E at the preferred base 0x10000000
#define ASM_NULL_RVA  0xBE7C   // VA 0x1000BE7C
static BYTE* hMod_base;
static int NomonoPatchByte(unsigned rva, unsigned char expect, unsigned char set, const char* what)
{
    BYTE* site = hMod_base + rva;
    if (*site != expect) { Log("nomono: %s site at +%X not at expected state (%02X) - NOT patched", what, rva, *site); return 0; }
    DWORD opv; VirtualProtect(site, 1, PAGE_READWRITE, &opv);
    *site = set;
    VirtualProtect(site, 1, opv, &opv);
    FlushInstructionCache(GetCurrentProcess(), site, 1);
    return 1;
}

// called from the d3d9 telemetry thread once TeknoMW3S.dll is loaded
// DEFAULT-ON since the bot-storm crashes: the Tekno mono GameLogger dies on the mass
// bot connect/disconnect waves (0xC0000005 @mono+0xB18E read @0x120, esi=0 - three
// evening runs at 17 bots, all at the post-rotation refill) - the plugin layer is
// unused on this server (pure GSC mod), so the mono hooks are on unless explicitly
// disabled with TEKNO_NOMONO=0
void NomonoTryInstall(void)
{
    if (g_nomonoInstalled) return;
    // SERVER PROCESS ONLY: the user's client also loads this d3d9.dll, and the client's
    // Tekno mono layer must stay untouched
    if (!GetModuleHandleA("iw5mp_server.exe")) return;
    char v[8]; DWORD nv = GetEnvironmentVariableA("TEKNO_NOMONO", v, sizeof(v) - 1);
    if (nv > 0 && nv < sizeof(v) && v[0] == '0') { Log("nomono: OFF (TEKNO_NOMONO=0)"); return; }
    HMODULE m = GetModuleHandleA("TeknoMW3S.dll");
    if (!m) return;
    hMod_base = (BYTE*)m;
    int n = NomonoPatchIat(m);
    int f1 = NomonoPatchByte(SHM_FATAL_RVA, 0x75, 0xEB, "SHManager-fatal");
    int f2 = NomonoPatchByte(ASM_NULL_RVA, 0x75, 0xEB, "assembly-NULL-fatal");
    g_nomonoInstalled = 1;
    Log("nomono: ON (default; TEKNO_NOMONO=0 to disable) - IAT-hooked %d mono imports, SHManager-fatal %s, assembly-NULL-fatal %s - mono is booted but unused", n, f1 ? "JMP-patched" : "NOT PATCHED", f2 ? "JMP-patched" : "NOT PATCHED");
}
