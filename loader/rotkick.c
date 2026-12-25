// rotkick.c - kick every test-client before ANY map transition (map_rotate, start_map_rotate,
// fast_restart, map_restart, map). Proof (smoke 2026-12-24): a server-side "kick <num>"
// frees the client's whole variable tree (~1.1k nodes/bot; used 30702 -> 15709 for 13 bots),
// while the GSC builtin kick() and the rotation itself leave the trees pinned - each rotation
// added ~18.5k orphan parent-nodes, and the second rotation died in
// "exceeded maximum number of parent script variables".
//
// How: the command handlers are NOT patched in-place (the engine also calls them through
// cmd_function_t fields and a handler+4 alias - an in-place E9 at the entry crashed there,
// 0xC0000096 at handler+0x10). Instead the static cmd_function_t structs are located in the
// engine .data by the (namePtr, handlerVA) pair and the handler pointer is re-pointed at a
// plain cdecl wrapper, so every call path goes through the kick first. The structs are
// filled by Cmd_AddCommand at SV init, so the scan runs in a retry thread (an EarlyInstall
// call found nothing, first run: 0/5). For the raw map_rotate handler the kick is gated on
// the rotation-pending flag (0x575D92C): the handler also runs when nothing is pending and
// would only print an error. TEKNO_ROTKICK=0 disables.
#include "hook_core.h"
#include <windows.h>

extern void Log(const char* fmt, ...);

#define KICKCLIENTNUM 0x4E4720   // int (__cdecl*)(int clientNum, const char* reason)
#define SVS_CLIENTS   0x049EB690 // client_t array base (botcmd.c keeps the same constants)
#define CLIENT_STRIDE 0x78688
#define SVS_MAXCLIENTS 0x049EB68C // svs.maxclients (addtestclient.c decoded the svs header)
#define ROTATION_FLAG 0x0575D92C // start_map_rotate sets it; map_rotate refuses without it
#define SV_RUNNING    0x1B7B424  // serverActive_t*; byte[ptr+0x0C] != 0 = server running
#define CL_NAME       0x670      // client_t live name string (addtestclient.c SlotIsFree checks it)
#define CL_USERINFO   0x20E94    // client_t userinfo buffer (SlotIsFree checks it)

extern LONG g_isBot[64];   // botcmd.c: slots we created via GI_AddTestClient
extern void BotCmd_ClearSlot(int num);   // botcmd.c: forget a slot's script input
static volatile LONG g_sweepPending = 0;   // set by RotKickAll, consumed by RotKickSweepPending (entryhook)

static const struct { unsigned nameVA; unsigned handlerVA; const char* name; } g_cmds[] = {
    { 0x6E69C4, 0x4E4130, "map_rotate" },       // gateOnFlag handled by Wrapper0
    { 0x6E69C4, 0x4E4640, "start_map_rotate" }, // same name string, different handler/struct
    { 0x6E69AC, 0x4E2940, "fast_restart" },
    { 0x6E69D0, 0x4E2990, "map_restart" },
    { 0x6EDCC0, 0x4E5290, "map" },
};
#define NUM_HOOKS 5

typedef int (__cdecl *KickFn)(int clientNum, const char* reason);
typedef void (__cdecl *CmdHandler)(void);
static KickFn g_kickFn;
static CmdHandler rk_orig[NUM_HOOKS];
static DWORD g_kickedTotal = 0;
static volatile unsigned char* g_rotFlag = NULL;   // engine 0x575D92C

void InstallRotKick(void);                     // d3d9.c entry
static DWORD WINAPI RotKickScanThread(LPVOID p);
static int RotKickScanOnce(void);

static void RotKickAll(void)
{
    // these handlers can fire before svs.clients is initialized (crash 20:28: startup
    // garbage looked like an active client and the drop call AVed on it)
    DWORD svr = *(volatile DWORD*)(ULONG_PTR)SV_RUNNING;
    if (!svr || *(volatile BYTE*)(ULONG_PTR)(svr + 0x0C) == 0) return;
    int maxc = *(volatile int*)(ULONG_PTR)SVS_MAXCLIENTS;
    if (maxc < 1 || maxc > 64) maxc = 18;
    int kicked = 0;
    Log("rotkick: entering kick loop (maxc %d)", maxc);   // BEFORE any kick: the crash at 20:46 died silently mid-loop
    for (int i = 0; i < maxc; i++)
    {
        if (!g_isBot[i]) continue;   // our test-client slots only - the human player is never touched
        BYTE* cl = (BYTE*)(ULONG_PTR)(SVS_CLIENTS + (size_t)i * CLIENT_STRIDE);
        if (*(volatile DWORD*)cl == 0) continue;   // inactive slot
        Log("rotkick: kicking bot slot %d", i);
        g_kickFn(i, "rotating");   // host-player and other safety checks live inside 0x4E4720
        kicked++;
    }
    g_kickedTotal += kicked;
    // the sweep itself CANNOT run here: SV_DropClient settles the slot state one frame after
    // the kick (an in-wrapper sweep swept 0 of 13, smoke 20:51). RotKickSweepPending() is
    // called from entryhook.c on the NEW map - the slots are long-settled there.
    if (kicked) InterlockedExchange(&g_sweepPending, 1);
    Log("rotkick: kicked %d bots before map transition (total %lu), sweep armed for the next map load", kicked, g_kickedTotal);
}

// ---- pool-pressure auto-kick (the 75% relief valve) --------------------------------
// the script-variable parent pool (0x1CFBB00, 8-byte entries, 71680 slots) exhausts at
// high bot counts: a conversion/spawn storm over the ~80% mark = "exceeded maximum number
// of parent script variables" + the VM freeze + the mono crash. The relief valve: a 5s
// monitor walks the pool; at >=75% ONE bot slot is kicked (its whole variable tree frees
// ~3k nodes), the addtestclient pump re-fills it - a controlled drop instead of a hard
// pool death. TEKNO_POOLKICK=0 disables, TEKNO_POOLKICK_PCT overrides the trigger.
#define PARENT_POOL_BASE 0x01CFBB00
#define PARENT_POOL_MAX  71680
// the child pool: ONE base, TWO 16-byte-stride regions of 0xC800 entries each (child0
// [0..0xC800), child1 [0xC800..0x19000)); free marker 0x18 at byte+6, never-used 0.
// The live failure mode at 17 bots: child1 runs to 97% while the parent sits lower -
// the exhaustion breaks the SL/pair resolver and the VM ghosts (0x4DECA6 into the stock
// zone) / the Tekno mono GameLogger dies - all three 12-25 evening runs died this way
// with ZERO parent-valve kicks, hence the child watch.
#define CHILD_POOL_BASE   0x01D87B00
#define CHILD_REGION_ENTRIES 0xC800
#define CHILD_STRIDE      16
#define CHILD_FREE_BYTE   6
#define POOLKICK_COOLDOWN 6000

static DWORD g_poolkick_lastkick = 0;
static LONG g_poolkick_pct = 75;

static DWORD PoolParentUsedPct(void)
{
    const BYTE* base = (const BYTE*)(ULONG_PTR)PARENT_POOL_BASE;
    DWORD used = 0;
    for (DWORD i = 0; i < PARENT_POOL_MAX; i++)
    {
        const BYTE t = base[(size_t)i * 8 + 4];
        if (t != 0x18 && t != 0) used++;   // the probe's counting: 0x18=free, 0=never-used
    }
    return used * 100 / PARENT_POOL_MAX;
}

static DWORD PoolChildUsedPct(DWORD region)
{
    const BYTE* base = (const BYTE*)(ULONG_PTR)(CHILD_POOL_BASE + (size_t)region * CHILD_REGION_ENTRIES * CHILD_STRIDE);
    DWORD used = 0;
    for (DWORD i = 0; i < CHILD_REGION_ENTRIES; i++)
    {
        const BYTE t = base[(size_t)i * CHILD_STRIDE + CHILD_FREE_BYTE];
        if (t != 0x18 && t != 0) used++;   // same counting: 0x18=free, 0=never-used
    }
    return used * 100 / CHILD_REGION_ENTRIES;
}

static DWORD WINAPI PoolAutoKickThread(LPVOID p)
{
    (void)p;
    // the kick fn resolves in the rotkick scan thread; wait for it
    while (!g_kickFn) Sleep(1000);
    Log("poolautokick: armed (trigger %d%%)", g_poolkick_pct);

    int tick = 0;

    for (;;)
    {
        // aggressive polling: the refill bursts add up to +29k nodes in <=30s - the old
        // 5s cadence with a 12s cooldown answered too late and the pool died mid-storm
        Sleep(1500);

        if (!g_kickFn) continue;

        tick++;

        // the same sv gate as RotKickAll: no running server = no pools worth watching
        DWORD svr = *(volatile DWORD*)(ULONG_PTR)SV_RUNNING;
        if (!svr || *(volatile BYTE*)(ULONG_PTR)(svr + 0x0C) == 0) continue;

        // the hottest of the three pools drives the valve
        const DWORD pctP = PoolParentUsedPct();
        const DWORD pctC0 = PoolChildUsedPct(0);
        const DWORD pctC1 = PoolChildUsedPct(1);
        DWORD pct = pctP; const char* which = "parent";
        if (pctC0 > pct) { pct = pctC0; which = "child0"; }
        if (pctC1 > pct) { pct = pctC1; which = "child1"; }

        // the pressure telemetry: one line a minute, so the pool levels are visible in
        // the log BEFORE a death - the 17-bot deaths never reached the kick trigger
        if (tick % 40 == 0)
            Log("poolautokick: pressure parent %d%% child0 %d%% child1 %d%%", pctP, pctC0, pctC1);

        if (pct < (DWORD)g_poolkick_pct) continue;

        const DWORD now = GetTickCount();
        if (now - g_poolkick_lastkick < POOLKICK_COOLDOWN) continue;
        g_poolkick_lastkick = now;

        // kick bot slots (the lowest active): one tree frees ~3k nodes, the pump re-adds
        // it and the pool breathes; the next check re-evaluates.
        // >=85% = a burst in progress: take TWO slots in one pass
        int kicks = (pct >= 85) ? 2 : 1;
        int maxc = *(volatile int*)(ULONG_PTR)SVS_MAXCLIENTS;
        if (maxc < 1 || maxc > 64) maxc = 18;
        int kicked = -1;
        int kicked2 = -1;
        for (int i = 0; i < maxc && kicks > 0; i++)
        {
            if (!g_isBot[i]) continue;
            BYTE* cl = (BYTE*)(ULONG_PTR)(SVS_CLIENTS + (size_t)i * CLIENT_STRIDE);
            if (*(volatile DWORD*)cl == 0) continue;   // inactive slot
            g_kickFn(i, "pool pressure relief");
            if (kicked < 0) kicked = i; else kicked2 = i;
            kicks--;
        }

        if (kicked >= 0)
            Log("poolautokick: %s %d%% (parent %d%% child %d%%/%d%%) -> kicked bot %d%s (the pump will re-fill)", which, pct, pctP, pctC0, pctC1, kicked, kicked2 >= 0 ? "" : "", kicked2);
        else
            Log("poolautokick: %s %d%% but no bot slots to kick", which, pct);
    }
}

// zombie sweep, run from entryhook.c on the new map (game thread): wipe name/userinfo/g_isBot
// of every settled bot slot so addtestclient.c SlotIsFree() re-uses slots 0..12 instead of
// walking up to 13+ (smoke 20:48: refill stalled at 5 bots on slots 13-17).
void RotKickSweepPending(void)
{
    if (!InterlockedExchange(&g_sweepPending, 0)) return;
    int maxc = *(volatile int*)(ULONG_PTR)SVS_MAXCLIENTS;
    if (maxc < 1 || maxc > 64) maxc = 18;
    int swept = 0;
    for (int i = 0; i < maxc; i++)
    {
        if (!g_isBot[i]) continue;
        BYTE* cl = (BYTE*)(ULONG_PTR)(SVS_CLIENTS + (size_t)i * CLIENT_STRIDE);
        int st = *(volatile int*)cl;
        if (st == 5) continue;                   // genuinely playing - leave it
        if (st != 0 && st != 1 && st != 3) continue;
        memset(cl + 0x670, 0, 0x20);             // live name string (SlotIsFree checks it)
        memset(cl + 0x20E94, 0, 0x80);           // userinfo buffer (SlotIsFree checks it)
        *(volatile int*)cl = 0;                  // force CS_FREE (the engine re-primes kicked slots to state 3 on the new map without a ClientBegin)
        BotCmd_ClearSlot(i);
        InterlockedExchange(&g_isBot[i], 0);
        swept++;
    }
    for (int i = 0; i < maxc; i++)
    {
        if (g_isBot[i]) Log("rotkick: slot %d still marked (state %d)", i, *(volatile int*)(ULONG_PTR)(SVS_CLIENTS + (size_t)i * CLIENT_STRIDE));
    }
    Log("rotkick: swept %d zombie bot slots on the new map", swept);
}

static void RotKickAllIfPending(void) { if (*g_rotFlag) RotKickAll(); }

static void Wrapper0(void) { RotKickAllIfPending(); rk_orig[0](); }
static void Wrapper1(void) { RotKickAll();           rk_orig[1](); }
static void Wrapper2(void) { RotKickAll();           rk_orig[2](); }
static void Wrapper3(void) { RotKickAll();           rk_orig[3](); }
static void Wrapper4(void) { RotKickAll();           rk_orig[4](); }
static CmdHandler g_wrappers[NUM_HOOKS] = { Wrapper0, Wrapper1, Wrapper2, Wrapper3, Wrapper4 };

void InstallRotKick(void)
{
    char v[8]; DWORD nv = GetEnvironmentVariableA("TEKNO_ROTKICK", v, sizeof(v) - 1);
    if (nv > 0 && nv < sizeof(v) && v[0] == '0') { Log("rotkick: OFF (TEKNO_ROTKICK=0)"); return; }
    // cmd_function_t structs are filled by the engine's Cmd_AddCommand calls at SV init -
    // an EarlyInstall-time scan finds nothing (first run: 0/5). Retry in a thread until found.
    HANDLE h = CreateThread(NULL, 0, RotKickScanThread, NULL, 0, NULL);
    if (h) CloseHandle(h);

    // the pool-pressure relief valve (TEKNO_POOLKICK=0 disables)
    char pv[8]; DWORD npv = GetEnvironmentVariableA("TEKNO_POOLKICK", pv, sizeof(pv) - 1);
    if (npv > 0 && npv < sizeof(pv) && pv[0] == '0') { Log("poolautokick: OFF (TEKNO_POOLKICK=0)"); return; }
    char pp[8]; npv = GetEnvironmentVariableA("TEKNO_POOLKICK_PCT", pp, sizeof(pp) - 1);
    if (npv > 0 && npv < sizeof(pp)) { int v = atoi(pp); if (v >= 30 && v <= 95) g_poolkick_pct = v; }

    HANDLE h2 = CreateThread(NULL, 0, PoolAutoKickThread, NULL, 0, NULL);
    if (h2) CloseHandle(h2);
}

static DWORD WINAPI RotKickScanThread(LPVOID p)
{
    (void)p;
    for (int attempt = 0; attempt < 60; attempt++)   // up to 5 min: retry until the engine registers the commands
    {
        Sleep(5000);
        if (RotKickScanOnce()) return 0;
    }
    Log("rotkick: giving up - cmd_function_t never appeared");
    return 0;
}

static int RotKickScanOnce(void)
{
    BYTE* base = (BYTE*)GetModuleHandleA(NULL);
    g_kickFn = (KickFn)(base + (KICKCLIENTNUM - 0x400000));
    g_rotFlag = (volatile unsigned char*)(base + (ROTATION_FLAG - 0x400000));

    // engine .data writable range: rva 0x389000, vsz 0x5D015BC (BSS included)
    BYTE* dataStart = base + 0x389000;
    SIZE_T dataLen = 0x5D015BC;

    int ok = 0;
    for (int k = 0; k < NUM_HOOKS; k++)
    {
        if (rk_orig[k]) { ok++; continue; }   // already hooked by a previous attempt
        unsigned nameVA = g_cmds[k].nameVA;
        unsigned handlerVA = g_cmds[k].handlerVA;
        DWORD* d = (DWORD*)dataStart;
        SIZE_T n = dataLen / 4;
        DWORD* nameSlot = NULL;
        for (SIZE_T i = 0; i + 8 < n; i++)
        {
            if (d[i] != nameVA) continue;
            // handler field sits within +-0x40 bytes of the name field in cmd_function_t
            for (int off = -16; off <= 16; off++)
            {
                if (!off) continue;
                DWORD* f = d + i + off;
                if ((SIZE_T)f < (SIZE_T)dataStart) continue;
                if (*f == handlerVA) { nameSlot = f; break; }
            }
            if (nameSlot) break;
        }
        if (!nameSlot)
        {
            Log("rotkick: %s cmd_function_t not found yet (name %08X handler %08X)", g_cmds[k].name, nameVA, handlerVA);
            continue;
        }
        DWORD op;
        if (!VirtualProtect(nameSlot, 4, PAGE_READWRITE, &op)) { Log("rotkick: VirtualProtect failed for %s", g_cmds[k].name); continue; }
        *nameSlot = (DWORD)(ULONG_PTR)g_wrappers[k];
        VirtualProtect(nameSlot, 4, op, &op);
        FlushInstructionCache(GetCurrentProcess(), nameSlot, 4);
        rk_orig[k] = (CmdHandler)(ULONG_PTR)handlerVA;
        Log("rotkick: %s handler %08X -> wrapper (struct field %08X)", g_cmds[k].name, handlerVA, nameSlot);
        ok++;
    }
    if (ok == NUM_HOOKS) Log("rotkick: %d/%d map-transition handlers hooked - clients are kicked before every rotation/restart", ok, NUM_HOOKS);
    return ok == NUM_HOOKS;
}
