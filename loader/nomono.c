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

// called from the d3d9 telemetry thread once TeknoMW3S.dll is loaded
void NomonoTryInstall(void)
{
    if (g_nomonoInstalled) return;
    char v[8]; DWORD nv = GetEnvironmentVariableA("TEKNO_NOMONO", v, sizeof(v) - 1);
    if (!(nv > 0 && nv < sizeof(v) && v[0] == '1')) return;   // opt-in
    HMODULE m = GetModuleHandleA("TeknoMW3S.dll");
    if (!m) return;
    int n = NomonoPatchIat(m);
    g_nomonoInstalled = 1;
    Log("nomono: TEKNO_NOMONO=1 - IAT-hooked %d mono imports in TeknoMW3S.dll: InfinityScript opens to a fake handle, method lookups NULL, runtime_invoke no-op", n);
}
