// addtestclient.c - GSC builtin "addtestclient" for TeknoMW3 (IW5 DS 1.4.382).
//
// TeknoMW3 removed addtestclient twice: the TeknoMW3S.dll export GI_AddTestClient is
// "xor eax,eax; ret", and the engine's GSC builtin table (id 331) points at an empty
// stub (0x47B700). This file installs a real builtin handler in slot 331 (table
// @ 0x1BF84E4, filled by FUN_004A2DA0 from {handler,id} rows).
//
// CONNECT STRATEGY (v2 - the SV_DirectConnect path):
// The previous version hand-built the client slot (userinfo memset, Netchan_Setup,
// rate/snaps fields, manual state=3, deferred SV_ClientBegin/SV_ClientEnterWorld).
// One bot worked; the 2nd add_bot crashed the VM cursor (0xDECA6) because the engine
// invariants around a freshly connected slot were only partially replicated.
//
// The correct approach is the one master131 shipped for the Steam 1.9.461 server
// (ItsMods "[Release] MW3 Server Addon Extensions", credits NTAuthority for the
// original AddTestClients code): tokenize a REAL "connect" command string and call
// the engine's own SV_DirectConnect with a NA_BOT address - the engine then does
// netchan, userinfo parsing, SV_ClientBegin, gamestate bookkeeping itself.
// Addresses below were re-derived for OUR 1.4.382 exe with Ghidra headless:
//
//   SV_Cmd_TokenizeString(char*)      0x4BF6E0  (wrapper -> FUN_004bf600)
//   SV_Cmd_EndTokenizedString()       0x4BF710  (pops sv_cmd argc @ 0x1B3EB98)
//   SV_DirectConnect(netadr_t 6dw)    0x4E8200  (cdecl; validated fields:
//        protocol  == FUN_0051B440() = 19816 (0x4D68)
//        checksum  == FUN_004199F0() (hash over the 4 stat CSV tables)
//        statver   "%d %d" == FUN_004C1E50() FUN_004C1E70() (mp/playerdata.def hash)
//        qport     used for the duplicate check; challenge SKIPPED when adr.type==0
//                  (NA_BOT): FUN_004D1DC0 returns 1 for type 0 and 2)
//   SV_BotFrame()                     0x4EC790  (hooked: runs on the game thread in
//                  SV_Frame, outside any GSC VM frame - where the connect must happen:
//                  SV_DirectConnect -> SV_ClientBegin -> GSC "begin"/"connected"
//                  callbacks; doing that inside the VM re-enters the VM = crash 0xDECA6)
//   SV_BotUsercmd(client in EDI)      0x4EC5F0  (existing botcmd.c hook does the
//                  deferred SV_ClientEnterWorld one frame later)
//   svs.clients 0x049EB690 stride 0x78688; svs.maxclients *(int*)0x049EB68C
//   client+0x28 = netchan remote adr type (0 = NA_BOT, this is what SV_BotFrame tests);
//   client+0x30 = netchan remote adr port; name +0x21428 (set by SV_ClientEnterWorld from \name\); qport +0x41CA6.
//   steamid (8 bytes) lands at client+0x452B8 from \steamid\ in the userinfo.
//
// The builtin itself ONLY finds a free slot and marks it (inside the VM no engine
// connect code may run). The next SV_BotFrame frame performs the whole connect.

#include <windows.h>
#include <stdio.h>
#include "hook_core.h"

#define GSC_BUILTIN_TABLE  0x1BF84E4
#define GSC_ID_ADDTESTCLIENT 331
#define SCR_ADD_ENTITY     0x4DE360
#define SVS_CLIENTS        0x049EB690
#define SVS_MAXCLIENTS     0x049EB68C
#define CLIENT_STRIDE      0x78688
#define CL_STATE           0x00
#define SV_ENTER_WORLD     0x4E6E10
#define SV_CLIENT_BEGIN    0x477CA0
#define CL_USERINFO        0x20E94
#define CL_ADR_TYPE         0x28     // netchan remote address type: 0 = NA_BOT / empty, anything else = a real (human) client


#define NETCHAN_SETUP      0x4D1AF0
typedef void (__cdecl *NetchanSetupFn)(int sock, void* chan, void* adr, int a4, int a5, int a6, int a7, int a8, int a9, int a10, int a11, int a12, int a13);
#define SV_CLIENT_BEGIN    0x477CA0
#define SVS_TIME           0x049EB680

// --- in-game server browser fix (TeknoMW3 client patch) ---------------------------------
// The client's server browser counts "players" as (player lines - lines containing " 999 \""):
// TeknoMW3C.dll 0x1001ba70 counts the literal " 999 \"" in the replyserverinfo player list and
// the row parser (0x1001bfd9) subtracts it. The browser reply prints client_t.ping as the second
// number: the reply loop (iw5mp_server.exe 0x4EB580) reads it at 0x4A0CB08 + i*0x78688, i.e.
// SVS_CLIENTS + i*CLIENT_STRIDE + 0x21478 here (0x4A0CB08 = SVS_CLIENTS + 0x21478; the first %i
// in that format is the party ping - getter 0x489220 - which shows up as the "score" column).
// client_t.ping is written every frame by SV_CalcPings (0x4EC1E0, called from SV_Frame 0x4EC990):
// state != 5 -> 999; state 5 without a frame-history pointer (client+0x21424 == NULL, our NA_BOT
// slots) -> 999; otherwise the median of the stored frame pings, clamped to 999. Bots never get
// frame history, so they stay 999 forever -> the browser subtracts every bot. Hook SV_CalcPings
// and give bots a small real-looking ping after the original runs; only values of exactly 999
// are rewritten. The in-game scoreboard (Tab) reads a different field and is untouched.
#define G_ENTITIES         0x018FBB28
#define ENT_STRIDE         0x274
#define GCLIENT_OFF        0x158        // gentity_t->gclient (ClientThink_real 0x476460: mov eax,[ebx+0x158])
#define GCLIENT_SESSION    0x3338       // gclient->sess.sessionState (ClientThink_player 0x475DD5: cmp [ebp+0x3338],2; jnz 0x47644f = only "playing" clients think) - rizin 2026-12-22, was 0x330C (wrong, the sweep read garbage and never reclaimed a spectator slot)
#define SESSION_PLAYING    2
#define RELOAD_GRACE_MS    8000        // map reload: wait this long before reclaiming stale bot slots
#define RELOAD_SWEEP_MS    45000       // ... and keep checking this long (late loads)

// engine dvar access (rizin): 0x51D290 = Dvar_FindVar (name in EDI, dvar_t* in EAX, no stack args), used
// by every Dvar_GetXxx wrapper (0x51D340/0x51D370); 0x51D370 = int __cdecl Dvar_GetInt(const char*)
// (type 5/6 -> current int at +0xC, anything else -> atoi(current.string), 0 when the dvar does not exist).
// dvar_t is 0x4C bytes: +0x00 name, +0x08 type (byte), +0x0C current, +0x1C latched, +0x2C resetState.
static void* DvarFindVar(const char* name)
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
typedef int (__cdecl* DvarGetIntFn)(const char* name);
#define BOTS_ADD_DVAR "bots_add"
// The pump's bot count: engine dvar "bots_add" (admin\Server.cfg: set bots_add 6, or the console),
// default 10, re-read on every pump pass, never the last 2 slots (humans). Older loader code parsed
// Server.cfg by hand because the loader had no engine dvar access; here the engine lookup is
// available, so the dvar is read where it actually lives.
// bots_add (admin\Server.cfg: set bots_add 10, or the console / RCON): how many bots to keep connected.
// DEFAULT 0 = bots are OFF until the server config asks for them (it used to be 10 unconditionally).
// Re-read every pump pass: raise it to add bots (one connect per second), lower it and the script side
// (bots.gsc bots_manage) kicks the surplus. Never the last 2 slots (humans).
static int BotTargetCount(int maxc)
{
    int n = 0;
    if (DvarFindVar(BOTS_ADD_DVAR)) n = ((DvarGetIntFn)0x51D370)(BOTS_ADD_DVAR);
    if (n < 0) n = 0;
    int cap = maxc - 1; if (cap < 0) cap = 0;   // ONE seat reserved for humans; botfill.gsc translates the live human count into bots_add (join -> one bot leaves)
    return n > cap ? cap : n;
}

// --- SV_DirectConnect connect path (see header comment) ---
#define SV_CMD_TOKENIZE    0x4BF6E0
#define SV_CMD_ENDTOKENIZE 0x4BF710
#define SV_DIRECT_CONNECT  0x4E8200
#define SV_BOT_FRAME       0x4EC790
#define GET_PROTOCOL       0x51B440
#define GET_CHECKSUM       0x4199F0
#define GET_STATMAJOR      0x4C1E50
#define GET_STATMINOR      0x4C1E70

typedef void (__cdecl *ScrAddEntityFn)(int entnum, int unknown);
typedef void (__cdecl *EnterWorldFn)(void* client, void* userinfo);
typedef const char* (__cdecl *ClientBeginRawFn)(int clientNum, unsigned short seq);
typedef void (__cdecl *SvCmdTokenizeFn)(const char* s);
typedef void (__cdecl *SvCmdEndTokenizeFn)(void);
typedef void (__cdecl *SvDirectConnectFn)(int a1, int a2, int a3, int a4, int a5, int a6);
typedef int  (__cdecl *FuncInt0Fn)(void);
extern void ConLog_Enable(int on);

static int g_testClientCounter = 0;
#define BOT_LIMIT 12  // sv_maxclients is 12 in Server.cfg
LONG g_isBot[64];                     /* shared with botcmd.c (EnterWorld step + usercmd) */
volatile LONG g_botNeedsEnter[64];    /* shared with botcmd.c: 1 = SV_ClientEnterWorld pending */

// ---- random unique bot names (the duplicate-bot1 fix + the random-nick feature) ------------
// Old naming: a global counter bot1..botN, reset to 0 on every map reload. On a map change the
// old roster is dropped ASYNCHRONOUSLY (the reclaim sweep runs up to 45 s), so a surviving old
// bot1 and a freshly connected bot1 lived side by side (seen live: two bot1 rows in `status`).
// Now: a random tag from the pool, assigned ONLY if no live slot holds it (g_slotNameIdx).
// Every name keeps the lowercase substring "bot" - the GSC bot detector relies on it
// (examples/bots/bots.gsc:115 issubstr( self.name, "bot" )).
// custom_scripts\bot_names.txt (one per line, <=14 chars) overrides the built-in pool.
static const char* const g_botTags[] = {
    "Vasily", "Cheeki", "Petro", "Ivan", "Sanya", "Tolik", "Gena", "Boris", "Misha", "Zhenya",
    "Oleg", "Pasha", "Dima", "Serega", "Vova", "Kolya", "Lyosha", "Grisha", "Fedya", "Stas",
    "Yura", "Slava", "Kostya", "Vitalik", "Ruslan", "Marat", "Timur", "Savva", "Senya", "Ignat",
    "Breeki", "Kvass", "Sputnik", "Medved", "Taranka", "Pelmeshka", "Kefir", "Zefir", "Solyanka", "Ukrop",
};
#define BOT_TAG_COUNT (int)(sizeof(g_botTags) / sizeof(g_botTags[0]))
static int g_slotNameIdx[64];          /* 0 = none; else 1-based index into g_botTags */
static char g_customNames[64][16];     /* custom_scripts\bot_names.txt */
static int g_customNameCount = -1;     /* -1 = not loaded yet */

void BotReleaseName(int slot)
{
    if (slot >= 0 && slot < 64) g_slotNameIdx[slot] = 0;
}

static void LoadCustomNames(void)
{
    g_customNameCount = 0;
    char path[MAX_PATH]; _snprintf(path, sizeof(path) - 1, "%s\\bot_names.txt", g_root);
    HANDLE h = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return;
    char buf[2048]; DWORD rd = 0; ReadFile(h, buf, sizeof(buf) - 1, &rd, NULL); CloseHandle(h); buf[rd] = 0;
    char* ctx = NULL; char* line = strtok_s(buf, "\r\n", &ctx);
    while (line && g_customNameCount < 64)
    {
        while (*line == ' ' || *line == '\t') line++;
        if (*line && *line != '/' && *line != ';')
        {
            _snprintf(g_customNames[g_customNameCount], 15, "%s", line);
            g_customNames[g_customNameCount][14] = 0;
            g_customNameCount++;
        }
        line = strtok_s(NULL, "\r\n", &ctx);
    }
    Log("addtestclient: custom bot_names.txt: %d name(s)", g_customNameCount);
}

// name for a new bot in `slot`: random, never equal to a name a LIVE slot already holds, and
// always containing "bot" (the GSC detector). Fallback: the classic bot<counter>.
static void PickBotName(int slot, char* out, int cap)
{
    static LONG seeded = 0;
    if (InterlockedCompareExchange(&seeded, 1, 0) == 0)
        srand(GetTickCount() ^ GetCurrentProcessId() ^ (DWORD)(ULONG_PTR)&g_slotNameIdx[0]);
    if (g_customNameCount < 0) LoadCustomNames();

    int poolCount = g_customNameCount > 0 ? g_customNameCount : BOT_TAG_COUNT;
    for (int attempt = 0; attempt < 40; attempt++)
    {
        int idx = rand() % poolCount;
        int taken = 0;
        for (int i = 0; i < 64; i++) if (i != slot && g_isBot[i] && g_slotNameIdx[i] == idx + 1) { taken = 1; break; }
        if (!taken)
        {
            g_slotNameIdx[slot] = idx + 1;
            if (g_customNameCount > 0) _snprintf(out, cap - 1, "%s", g_customNames[idx]);
            else _snprintf(out, cap - 1, "bot_%s", g_botTags[idx]);
            out[cap - 1] = 0;
            return;
        }
    }
    // pool exhausted (more live bots than names - practically impossible with 40 names): the
    // classic numbered fallback, still contains "bot"
    int n = ++g_testClientCounter;
    _snprintf(out, cap - 1, "bot%d", n);
    out[cap - 1] = 0;
}

// IS THIS SLOT REALLY FREE? "state == CS_FREE" alone was not enough: a human connecting is
// handed the slot by SV_DirectConnect but keeps state 0 for a few frames (challenge, loading),
// and the pump - scanning every frame - claimed that same slot in between. Two clients in one
// slot: the human got the bot's packets and was dropped with EXE_ERR_CLIENT_CMD_OVERFLOW
// ("disconnect: transmission error" on his screen) whenever he joined while the bots were
// connecting. Live 2026-12-23. A slot is free only when EVERY trace of a client is gone:
//   state == 0, the live userinfo string is empty, the netchan address type is 0 (a human is
//   NA_IP != 0), and we are not holding it ourselves (g_isBot / a pending enter).
static int SlotIsFree(BYTE* cl, int i)
{
    if (*(int*)(cl + CL_STATE) != 0) return 0;
    if (*(BYTE*)(cl + CL_ADR_TYPE) != 0) return 0;
    if (((char*)cl)[0x670] != 0 || ((char*)cl)[CL_USERINFO] != 0) return 0;
    if (g_isBot[i] || g_botNeedsEnter[i]) return 0;
    return 1;
}

volatile LONG g_mapEpoch = 0;        /* bumped by botcmd.c BotCmd_Reassert = the engine rebuilt the GSC builtin table = a FastFile (map) was loaded */
volatile LONG g_reclaimEpoch = 0;   /* bumped by the dispatcher on setarchive("botreclaim") = bots_init() runs on a new map: drop every slot */
extern void BotCmd_StockGeneratorOff(void);   /* botcmd.c: force the stock testClients_* generator off */
extern void BotCmd_ClearSlot(int num);        /* botcmd.c: forget a slot's script input */
extern void GscAddTestClient(void);           /* botcmd.c re-asserts slot 331 too (hardening R3) */
static volatile LONG g_returnSlot = -1;   // slot whose entity the next builtin call hands to GSC
static volatile LONG g_botPendingClaim = -1;   // slot the builtin claimed; connect runs next frame
static volatile LONG g_botQport = 27600;       // unique per bot (SV_DirectConnect dup check)


// Bot keeper duty (hardening R3): a bot never sends packets, so nothing in the engine ever
// refreshes its slot clocks (SV_CheckTimeouts would kick it) and never ACKs its reliable
// commands (overflow kick at sendSeq-ackSeq >= 0x81).
// The old BotKeeperThread did this from its OWN thread - unlocked writes into live client_t
// fields racing the game thread, UB-adjacent (the commit history shows live crashes of exactly
// this class). Every duty moved INTO CheckTimeoutsHook (botcmd.c), which already runs on the
// game thread once per frame inside SV_Frame: clocks, ackSeq, zombie-slot forget. The keeper
// thread is gone.

// Passive ClientBegin hook: kept from v1. SV_DirectConnect itself calls SV_ClientBegin,
// and the SV_BotUsercmd hook (botcmd.c) performs the deferred SV_ClientEnterWorld for
// state-3 bot slots one frame later; if that hook is not installed (or missed the slot)
// this hook is the safety net that enters the world right after ClientBegin.
static BYTE g_clientBeginStub[32];
static const char* __cdecl ClientBeginHook(int clientNum, unsigned short seq)
{
    const char* r = ((ClientBeginRawFn)g_clientBeginStub)(clientNum, seq);
    if (r == NULL && clientNum >= 0 && clientNum < 64 && g_isBot[clientNum] && InterlockedExchange(&g_botNeedsEnter[clientNum], 0) == 1)
    {
        BYTE* cl = (BYTE*)SVS_CLIENTS + (size_t)clientNum * CLIENT_STRIDE;
        ((EnterWorldFn)SV_ENTER_WORLD)(cl, (char*)(cl + 0x670));
        Log("addtestclient: re-entered world for bot %d on game thread -> state %d", clientNum, *(int*)cl);
    }
    return r;
}

static void InstallClientBeginHook(void)
{
    BYTE* fn = (BYTE*)SV_CLIENT_BEGIN;
    static const BYTE EXPECT[] = { 0x81, 0xEC, 0x04, 0x04, 0x00, 0x00, 0x53, 0x55, 0x56, 0x57 };
    if (memcmp(fn, EXPECT, sizeof(EXPECT)) != 0) { Log("addtestclient: SV_ClientBegin prologue mismatch - hook NOT installed"); return; }
    static const int PROLOGUE = 10;   // 81 EC 04 04 00 00 | 53 55 56 57
    memcpy(g_clientBeginStub, fn, PROLOGUE);
    g_clientBeginStub[PROLOGUE] = 0xE9;
    *(LONG*)(g_clientBeginStub + PROLOGUE + 1) = (LONG)((LONG_PTR)(fn + PROLOGUE) - (LONG_PTR)(g_clientBeginStub + PROLOGUE + 5));
    DWORD op; VirtualProtect(g_clientBeginStub, sizeof(g_clientBeginStub), PAGE_EXECUTE_READWRITE, &op);
    VirtualProtect(fn, PROLOGUE, PAGE_EXECUTE_READWRITE, &op);
    fn[0] = 0xE9;
    *(LONG*)(fn + 1) = (LONG)((LONG_PTR)(void*)ClientBeginHook - (LONG_PTR)(fn + 5));
    memset(fn + 5, 0x90, PROLOGUE - 5);
    VirtualProtect(fn, PROLOGUE, op, &op);
    Log("addtestclient: SV_ClientBegin hook installed");
}

// Userinfo inside the connect command. The fields SV_DirectConnect validates
// (protocol/checksum/statver) are filled by the engine's own functions, so the
// values are always exactly what THIS exe expects. \steamid\-1 marks the bot
// (lands at client+0x452B8, the xuid field).
// (BuildUserinfo removed: the userinfo is built inline in DoManualConnect, so the random
// name and the slot name field are always identical)


// SV_BotFrame prologue hook - the connect happens HERE: game thread, inside SV_Frame,
// with no GSC VM frame active (SV_DirectConnect -> SV_ClientBegin -> GSC "begin" ->
// callback_playerconnect -> "connected" all run from this context, exactly like they
// do for the deferred ClientBegin that already worked in v1).
static BYTE g_botFrameStub[24];
typedef void (__cdecl *BotFrameRawFn)(void);
// The connect pump: called every frame from the SV_CheckTimeouts hook (botcmd.c) on the
// game thread, outside any VM call. (SV_BotFrame only runs 3x at map load - FUN_004E9490 -
// so the SV_BotFrame hook alone can never serve a runtime connect.)
// Manual slot prep (v1 approach, PROVEN on TeknoMW3: SV_DirectConnect goes through Tekno's
// own connect validation -> "1004 Invalid challenge"; the manual path bypasses it entirely).
// Bug C note (BOTS_BUGLOG C): because bots never go through SV_DirectConnect (0x4E8200), its
// duplicate-address scan (NET_CompareAdr + qport over every slot, around 0x4E84B4) never sees a bot,
// and a human's NA_IP address cannot equal a bot's all-zero NA_BOT address either. Nothing is patched
// for C: the only "Connect due to ..." source left is a genuine duplicate client (same IP/qport), which
// is the engine working as designed. Re-check with "grep -a DROP:" on a fresh log before touching this.
// Prepare a free slot exactly like a connect would: userinfo, Netchan (NA_BOT), rate/snaps,
// name, state=CS_CONFIGURING. ClientBegin + EnterWorld are deferred to the pump (game thread).
static void DoManualConnect(int slot)
{
    BYTE* clients = (BYTE*)SVS_CLIENTS;
    int maxc = *(int*)SVS_MAXCLIENTS; if (maxc < 1 || maxc > 64) maxc = 18;
    BYTE* cl = clients + (size_t)slot * CLIENT_STRIDE;
    if (*(int*)(cl + CL_STATE) != 0) return;   // taken meanwhile
    char botname[16];
    PickBotName(slot, botname, sizeof(botname));
    int n = ++g_testClientCounter;

    // "stats already set" - the step the Steam AddTestClient addon does and we did not.
    // SV_ClientEnterWorld (0x4E6D2A) reads word [client+0x452B2] and, unless all 10 stat bits are
    // set, sends "requeststats\n" to the client and waits for stats that a bot never sends: the
    // slot stays half-initialised and sess.sessionState (gclient+0x3338) keeps being reset to 0,
    // so the engine never runs ClientSpawn's playing state and ignores every usercmd we feed it.
    // Offsets: Steam 1.9.461 addon uses 283322/269497/281785 with stride 0x78690; ours is 0x78688
    // and the documented xuid field is 8 bytes lower -> same shift for all three.
    *(short*)(cl + 0x452B2) = 0x3FF;           // stat flags: every stat marked "already set"
    memset(cl + 0x41CB1, 0, 0x2FFC);         // stats / playerdata block
    memset(cl + 0x44CB1, 0, 0x600);          // trailing block (ends right before the xuid)

    char userinfo[1024];
    {
        // \name\bot_%s - random unique tag (hardening: the duplicate-bot1 fix). The userinfo is
        // built here rather than by BuildUserinfo so the name and the slot name stay identical.
        _snprintf(userinfo, sizeof(userinfo),
            "\\name\\%s\\cl_guid\\00000000000000000000000000000000\\xuid\\%016I64x"
            "\\rate\\25000\\snaps\\20\\cl_punkbuster\\0\\cl_anonymous\\0"
            "\\weap\\1\\cl_allowdownload\\0\\sex\\male\\personality\\0\\purity\\0"
            "\\cl_voice\\0\\team\\axis\\steamid\\-1\\bot\\1",
            botname, (unsigned long long)(0x110000100000000ULL + (unsigned)n));
        userinfo[sizeof(userinfo) - 1] = 0;
    }

    // SV_GetUserinfo reads client+0x670 (the live userinfo string)
    memset(cl + 0x670, 0, 0x400);
    strncpy((char*)(cl + 0x670), userinfo, 0x3FF);
    // zero the remote-address area so snapshot probes see an empty sequence
    memset(cl + 0x41C80, 0, 0x80);
    // SV_ClientEnterWorld copies 44 bytes of userinfo from the slot's own copy area
    memset(cl + CL_USERINFO, 0, 0x80);
    strncpy((char*)(cl + CL_USERINFO), userinfo, 0x7F);

    // netchan (client+0x18, 0x630 bytes) with a NA_BOT address (type 0)
    int adr[7] = { 0, 0, 0, 0, 0, 0, 0 };
    ((NetchanSetupFn)NETCHAN_SETUP)(4, cl + 0x18, adr, 0, 0, 0, 0, 0, 0,
                                     (int)(cl + 0x21494), 0x20000, (int)(cl + 0x41494), 0x800);
    *(int*)(cl + 0x28) = 0;   // force NA_BOT (SV_BotFrame/SV_BotUsercmd gate on it)

    // fields SV_SendClientMessages divides by / validates
    *(int*)(cl + 0x2148C) = 25000;        // rate (a zero crashes with #DE)
    *(int*)(cl + 0x21490) = 20;           // snaps
    *(int*)(cl + 0x21494) = 0x7FFFFFFF;   // maxsnapshots

    // client->name is +0x21428 (16 bytes): SV_ClientEnterWorld 0x4E70EC does
    // Info_ValueForKey(client+0x670, "name") -> strncpy(client+0x21428, ., 0x10). The old +0x41C94
    // is inside the netadr_t area (0x41C80..0x41D00) - writing "botN" there only corrupted the
    // address and is why sv status showed an EMPTY name and "bot1" in the xuid column.
    memset(cl + 0x21428, 0, 0x10);
    // The engine's own copy at EnterWorld left the slot unnamed in sv status; write it here too so
    // the slot is named from the first frame (identical text, harmless if the engine rewrites it).
    _snprintf((char*)(cl + 0x21428), 0x0F, "%s", botname);
    memset(cl + 0x41C94, 0, 0x40);                     // keep the netadr tail clean, no text in it

    // mirror the tail of SV_DirectConnect for a slot that never sent a packet:
    // state = CS_CONFIGURING(3), clocks = svs.time, gamestate seq 0, +0x20E80 = -1
    *(int*)(cl + CL_STATE) = 3;
    int now = *(int*)SVS_TIME;
    *(int*)(cl + 0x2146C) = now;
    *(int*)(cl + 0x21464) = now;
    *(int*)(cl + 0x21468) = now;
    *(int*)(cl + 0x10) = 0;
    *(int*)(cl + 0x20E80) = -1;


    g_isBot[slot] = 1;
    g_botNeedsEnter[slot] = 2;   // 2 = SV_ClientBegin pending, then 1 = EnterWorld pending
    g_returnSlot = slot;
    Log("addtestclient: manual connect slot %d as '%s' (ClientBegin deferred)", slot, botname);
}

// Auto test clients: the dll itself connects the bots once the server is running frames (svs.time
// advancing past prematch start), one per second. No GSC involvement. The count is the engine dvar
// "bots_add" (default AUTO_BOTS, see BotTargetCount).
#define AUTO_BOTS        0    // default of dvar bots_add (0 = off until Server.cfg sets it)
#define AUTO_START_TIME  3000     // svs.time ms: bots start connecting right away (prematch window is held open by the GSC)
// join pacing is a DVAR now: seta bots_join_ms 3000 (a slow fill spreads the spawn-time
// variable churn after rotations; 0/missing = 1000)
static int JoinIntervalMs(void)
{
	int n = 0;
	if ( DvarFindVar( "bots_join_ms" ) ) n = ((DvarGetIntFn)0x51D370)( "bots_join_ms" );
	if ( n == 0 ) n = 1000;
	if ( n < 200 ) n = 200;
	if ( n > 30000 ) n = 30000;
	return n;
}
static int  g_autoSpawned = 0;
static int  g_lastSpawnTime = -1000000;

#define CLIENT_PING_OFFS  0x21478   // client_t.ping (SV_CalcPings writes it every frame)
#define BROWSER_PING      50
void BotBrowserPingFix(void)
{
    BYTE* clients = (BYTE*)SVS_CLIENTS;
    int maxc = *(int*)SVS_MAXCLIENTS; if (maxc < 1 || maxc > 64) maxc = 18;
    for (int i = 0; i < maxc; i++)
    {
        if (!g_isBot[i]) continue;
        BYTE* cl = clients + (size_t)i * CLIENT_STRIDE;
        if (*(int*)cl < 3) continue;                       // only listed (state >= 3) clients
        DWORD* ping = (DWORD*)(cl + CLIENT_PING_OFFS);
        if (*ping == 999) *ping = BROWSER_PING;
    }
}

// SV_CalcPings (0x4EC1E0) runs every frame and resets bot pings to 999 (see the block comment
// near the top of this file), so a one-shot write from the pump would not stick. Hook it and
// post-process instead.
typedef void (__cdecl *CalcPingsFn)(void);
static BYTE g_cpStub[32];
static void __cdecl CalcPingsHook(void)
{
    ((CalcPingsFn)g_cpStub)();
    BotBrowserPingFix();
}
void InstallCalcPingsHook(void)
{
    BYTE* fn = (BYTE*)0x4EC1E0;   // 83 EC 40 | 53 | 33 DB (SUB ESP,0x40; PUSH EBX; XOR EBX,EBX)
    static const BYTE EXPECT[] = { 0x83, 0xEC, 0x40, 0x53, 0x33, 0xDB };
    if (memcmp(fn, EXPECT, sizeof(EXPECT)) != 0) { Log("addtestclient: SV_CalcPings prologue mismatch - hook NOT installed"); return; }
    // PROLOGUE must be 6, not 8: the next instruction is a rel32 cmp dword [0x49EB68C],ebx which
    // cannot be copied into the stub (an 8-byte copy cuts it mid-encoding -> wild jump -> crash,
    // seen live: C0000005 from SV_Frame on the first frame).
    static const int PROLOGUE = 6;
    memcpy(g_cpStub, fn, PROLOGUE);
    g_cpStub[PROLOGUE] = 0xE9;
    *(LONG*)(g_cpStub + PROLOGUE + 1) = (LONG)((LONG_PTR)(fn + PROLOGUE) - (LONG_PTR)(g_cpStub + PROLOGUE + 5));
    DWORD op; VirtualProtect(g_cpStub, sizeof(g_cpStub), PAGE_EXECUTE_READWRITE, &op);
    VirtualProtect(fn, PROLOGUE, PAGE_EXECUTE_READWRITE, &op);
    fn[0] = 0xE9;
    *(LONG*)(fn + 1) = (LONG)((LONG_PTR)(void*)CalcPingsHook - (LONG_PTR)(fn + 5));
    memset(fn + 5, 0x90, PROLOGUE - 5);
    VirtualProtect(fn, PROLOGUE, op, &op);
    Log("addtestclient: SV_CalcPings hook installed (bots visible in the server browser)");
}

void BotPump(void)
{
    { static LONG ticks = 0; if (InterlockedIncrement(&ticks) == 400) Log("addtestclient: bot pump alive (400 frames)"); }
    // the stock random test-client generator must stay off (botcmd.c): a config re-exec can bring it back
    BotCmd_StockGeneratorOff();
    BotBrowserPingFix();   // belt-and-braces: the CalcPings hook covers it, this catches missed frames
    // live-bot count for the whole pump (the auto-fill gate reads it below)
    int liveBots = 0;
    {   // same test as the auto-spawn block: claimed slot whose client_t is not CS_FREE
        BYTE* c_ = (BYTE*)SVS_CLIENTS;
        int mx_ = *(int*)SVS_MAXCLIENTS; if (mx_ > 64) mx_ = 64;
        for (int i = 0; i < mx_; i++)
            if (g_isBot[i] && *(int*)(c_ + (size_t)i * CLIENT_STRIDE) != 0) liveBots++;
    }
    // GSC builtin path (kept for future script use): a pending claim from addtestclient()
    int claim = InterlockedExchange(&g_botPendingClaim, -1);
    if (claim >= 0) DoManualConnect(claim);

    // deferred SV_ClientBegin (needs==2) then SV_ClientEnterWorld (needs==1), ONE FRAME APART.
    // Both re-enter GSC (callbacks are script), so they must run here on the game thread at
    // VM depth 0 - exactly the context the engine's own load pump uses for ClientBegin.
    {
        BYTE* clients = (BYTE*)SVS_CLIENTS;
        int maxc = *(int*)SVS_MAXCLIENTS; if (maxc < 1 || maxc > 64) maxc = 64;
        for (int i = 0; i < maxc; i++)
        {
            if (!g_isBot[i] || g_botNeedsEnter[i] != 1) continue;
            BYTE* cl = clients + (size_t)i * CLIENT_STRIDE;
            if (*(int*)cl != 3) { g_botNeedsEnter[i] = 0; continue; }
            InterlockedExchange(&g_botNeedsEnter[i], 0);
            ((EnterWorldFn)SV_ENTER_WORLD)(cl, (char*)(cl + 0x670));
            Log("addtestclient: EnterWorld bot %d -> state %d", i, *(int*)cl);
        }
        for (int i = 0; i < maxc; i++)
        {
            if (!g_isBot[i] || g_botNeedsEnter[i] != 2) continue;
            BYTE* cl = clients + (size_t)i * CLIENT_STRIDE;
            int st = *(int*)cl;
            if (st != 3 && st != 2) { g_botNeedsEnter[i] = 0; continue; }
            InterlockedExchange(&g_botNeedsEnter[i], 1);
            const char* err = ((ClientBeginRawFn)SV_CLIENT_BEGIN)(i, *(unsigned short*)(cl + 0x41CA6));
            Log("addtestclient: ClientBegin bot %d -> err=%s state %d", i, err ? err : "(ok)", *(int*)cl);
        }
    }

    // auto test clients: maintain BotTargetCount() connected slots, one new connect per second.
    // Population-based (not one-shot): kicked/dropped/map-changed bots are replaced.
    {
        int now = *(int*)SVS_TIME;
        // --- script-driven reclaim (BOTS_BUGLOG A, the reliable signal) --------------------------
        // bots_init() on a new map sends setarchive("botreclaim"). On the FIRST map this arrives while the
        // bots are still connecting (the pump has just claimed slots): give them 2 s, then only drop slots
        // that are still not in the world (need != 0). On a later map every bot slot is stale: drop all.
        { static LONG prevReclaim = 0; static int reclaimAt = -1;
          if (prevReclaim != g_reclaimEpoch) { prevReclaim = g_reclaimEpoch; reclaimAt = now; Log("addtestclient: botreclaim seen (map reload #%ld)", prevReclaim); }
          if (reclaimAt >= 0 && now - reclaimAt > 2000)
          {
            reclaimAt = -1;
            if (g_reclaimEpoch == 1) Log("addtestclient: botreclaim #%ld = first map of this process: the pump's own bots stay", g_reclaimEpoch);
            else
            {
              BYTE* clients = (BYTE*)SVS_CLIENTS; int maxc2 = *(int*)SVS_MAXCLIENTS; if (maxc2 < 1 || maxc2 > 64) maxc2 = 18;
              int dropped = 0;
              for (int i = 0; i < maxc2; i++)
              {
                  if (!g_isBot[i]) continue;
                  BYTE* cl = clients + (size_t)i * CLIENT_STRIDE;
                  BotCmd_ClearSlot(i); InterlockedExchange(&g_botNeedsEnter[i], 0); InterlockedExchange(&g_isBot[i], 0); BotReleaseName(i);
                  memset(cl, 0, CLIENT_STRIDE); dropped++;
              }
              Log("addtestclient: botreclaim: dropped %d stale bot slot(s) of the previous map -> reconnect", dropped);
            }
          }
        }
        // --- after a map change the engine re-primes our NA_BOT slots itself: state 3 (CS_PRIMED), sess 1,
        // and nobody sends ClientBegin (a real client's netchan would). Seen live (rot-verify4): every slot
        // st3/need0/sess1 forever, "Spectators". Re-arm the deferred ClientBegin exactly like at connect.
        { static int rearmAt = -1; static LONG rearmEpoch = 0;
          if (rearmEpoch != g_mapEpoch) { rearmEpoch = g_mapEpoch; rearmAt = now + 3000; }   // 3 s after the new map's scripts loaded
          if (rearmAt >= 0 && now >= rearmAt)
          {
            rearmAt = -1;
            BYTE* clients = (BYTE*)SVS_CLIENTS; int maxc3 = *(int*)SVS_MAXCLIENTS; if (maxc3 < 1 || maxc3 > 64) maxc3 = 18;
            int rearmed = 0;
            for (int i = 0; i < maxc3; i++)
            {
                if (!g_isBot[i] || g_botNeedsEnter[i] != 0) continue;
                BYTE* cl = clients + (size_t)i * CLIENT_STRIDE;
                int st = *(int*)cl;
                if (st != 3) continue;
                InterlockedExchange(&g_botNeedsEnter[i], 2);   // 2 = ClientBegin pending (the executor below runs it on the game thread)
                rearmed++;
            }
            if (rearmed) Log("addtestclient: map change: %d primed bot slot(s) re-armed for ClientBegin", rearmed);
          }
        }
        // --- map reload detection (BOTS_BUGLOG A) ----------------------------------------------
        // Signals: svs.time going backwards (SV_SpawnServer restarts it) and the GSC builtin table being
        // rebuilt (botcmd.c BotCmd_Reassert bumps g_mapEpoch on every FastFile load). The engine does
        // nothing for our NA_BOT slots on a reload: a real client is re-entered by the engine (its netchan
        // answers the gamestate: SV_SendClientGameState cmp [client],4 -> SV_ClientEnterWorld, 0x4E7BF6 /
        // 0x4E7DF0), a bot's slot keeps state 5 with a blank gclient (sess.sessionState != 2 makes
        // ClientThink_player 0x475DD5 return at once) = "Spectators". After a grace period every such slot
        // goes back to CS_FREE (zeroed, exactly like at startup) and the population logic below re-creates
        // it through the normal connect flow. Deliberately NOT the reverted "CS_CONFIGURING + re-arm
        // ClientBegin" approach, which broke script init on the new map.
        { static int prevTime = 0; static LONG prevEpoch = -1; static int reloadAt = -1;
          static LONG staleLo = 0, staleHi = 0;      // the slots that were bots WHEN the reload was seen
          int reloaded = 0;
          if (now + 5000 < prevTime) { reloaded = 1; Log("addtestclient: map reload: svs.time %d -> %d", prevTime, now); }
          if (prevEpoch != g_mapEpoch) { prevEpoch = g_mapEpoch; reloaded = 1; Log("addtestclient: map reload: GSC builtin table rebuilt (epoch %ld)", g_mapEpoch); }
          if (reloaded)
          {   // only these slots may ever be reclaimed: a bot that connects AFTER the reload (state 5 but
              // not yet joined/spawned) must never be touched by the sweep
              staleLo = 0; staleHi = 0;
              for (int i = 0; i < 64; i++) if (g_isBot[i]) { if (i < 32) staleLo |= 1L << i; else staleHi |= 1L << (i - 32); }
              reloadAt = now; g_lastSpawnTime = now + RELOAD_GRACE_MS;
              // A new map is a new population: the bots get their names from this counter (bot%d), and
              // it used to run on across a map_restart - the next ten connected as bot11..bot20 while
              // the previous ten were still being dropped, so the round briefly held two sets and the
              // scoreboard listed twenty. Live 2026-12-23: "after a restart the old bots vanish and the
              // counter goes on from 11". Start the numbering over with the slots.
              g_autoSpawned = 0;
              g_testClientCounter = 0;   // the NAME counter (bot%d in DoManualConnect) - this is the one the user saw as "bot11+"
          }
          prevTime = now;
          if (reloadAt >= 0 && now - reloadAt > RELOAD_SWEEP_MS) { reloadAt = -1; staleLo = staleHi = 0; }
          if (reloadAt >= 0 && now - reloadAt > RELOAD_GRACE_MS)
          {
              BYTE* clients = (BYTE*)SVS_CLIENTS;
              int maxc2 = *(int*)SVS_MAXCLIENTS; if (maxc2 < 1 || maxc2 > 64) maxc2 = 18;
              for (int i = 0; i < maxc2; i++)
              {
                  if (!(i < 32 ? (staleLo & (1L << i)) : (staleHi & (1L << (i - 32))))) continue;
                  BYTE* cl = clients + (size_t)i * CLIENT_STRIDE;
                  if (*(int*)cl != 5) continue;                      // CS_ACTIVE but ...
                  BYTE* gc = *(BYTE**)((BYTE*)G_ENTITIES + (size_t)i * ENT_STRIDE + GCLIENT_OFF);
                  int sess = gc ? *(int*)(gc + GCLIENT_SESSION) : -1;
                  if (sess == SESSION_PLAYING) continue;             // ... the engine re-entered it: keep
                  BotCmd_ClearSlot(i);
                  InterlockedExchange(&g_botNeedsEnter[i], 0);
                  InterlockedExchange(&g_isBot[i], 0); BotReleaseName(i);
                  memset(cl, 0, CLIENT_STRIDE);                      // a fresh slot, like at startup
                  if (i < 32) staleLo &= ~(1L << i); else staleHi &= ~(1L << (i - 32));
                  Log("addtestclient: map reload: bot slot %d not playing after reload (sessionState %d) -> reclaimed for reconnect", i, sess);
              }
          }
        }
        // initial fill runs at FRAME pace (one connect per tick - 17 bots in under a second);
// the interval pacing applies only to REFILLS (post-rotation / dropped bots)
if (now > AUTO_START_TIME && (liveBots == 0 || now - g_lastSpawnTime > JoinIntervalMs()))
        {
            BYTE* clients = (BYTE*)SVS_CLIENTS;
            int maxc = *(int*)SVS_MAXCLIENTS; if (maxc < 1 || maxc > 64) maxc = 18;
            int target = BotTargetCount(maxc);
            liveBots = 0;       // recounted here: the hoisted count is from the frame top
            int humans = 0;     // real players: seat taken, not one of ours
            for (int i = 0; i < maxc; i++)
            {
                int st = *(int*)(clients + (size_t)i * CLIENT_STRIDE);
                if (g_isBot[i] && st != 0) liveBots++;
                if (!g_isBot[i] && st != 0) humans++;
            }
            // botfill: humans take the open seat - the bot count shrinks by the human count,
            // and ONE seat always stays free for the next human (botfill drop below kicks)
            if (humans > 0 && target > maxc - humans - 1) target = maxc - humans - 1;
            // A claimed slot that never reaches "playing" (after a map change one re-armed slot can sit in
            // CS_PRIMED for good) must not be treated as a free seat: the old count of state-5 slots saw
            // "9/10", connected an 11th bot, the script kicked the surplus, repeat - an endless
            // kick/connect loop after a map change (session 2026-12-22 14:2x). Such a slot is reclaimed
            // instead: 15 s in a non-active state -> back to CS_FREE, then the normal flow refills it.
            {
                static int stuckAt[64];
                for (int i = 0; i < maxc; i++)
                {
                    if (!g_isBot[i]) { stuckAt[i] = 0; continue; }
                    int st = *(int*)(clients + (size_t)i * CLIENT_STRIDE);
                    if (st == 5) { stuckAt[i] = 0; continue; }
                    if (st == 0) { stuckAt[i] = 0; continue; }
                    if (!stuckAt[i]) { stuckAt[i] = now; continue; }
                    if (now - stuckAt[i] > 15000)
                    {
                        BYTE* cl = clients + (size_t)i * CLIENT_STRIDE;
                        Log("addtestclient: slot %d stuck in state %d for %d ms -> reclaimed", i, st, now - stuckAt[i]);
                        BotCmd_ClearSlot(i); InterlockedExchange(&g_botNeedsEnter[i], 0); InterlockedExchange(&g_isBot[i], 0); BotReleaseName(i);
                        memset(cl, 0, CLIENT_STRIDE); stuckAt[i] = 0;
                    }
                }
            }
            // diagnostics: once per 2 s, the state of every bot slot (why no spawn / no reclaim after a map change)
            { static int diagAt = -1;
              if (g_autoSpawned > 0 && (diagAt < 0 || now - diagAt > 30000))
              {
                diagAt = now; char b[1024]; int n = _snprintf(b, sizeof(b) - 1, "addtestclient: pump live=%d/%d slots:", liveBots, target);
                for (int i = 0; i < maxc && n < (int)sizeof(b) - 40; i++) if (g_isBot[i])
                {
                    BYTE* cl = clients + (size_t)i * CLIENT_STRIDE; BYTE* gc = *(BYTE**)((BYTE*)G_ENTITIES + (size_t)i * ENT_STRIDE + GCLIENT_OFF);
                    n += _snprintf(b + n, sizeof(b) - 1 - n, " %d:st%d/need%d/sess%d", i, *(int*)cl, g_botNeedsEnter[i], gc ? *(int*)(gc + GCLIENT_SESSION) : -1);
                }
                Log(b);
              }
            }
            if (liveBots < target)
            {
                for (int i = 0; i < maxc; i++)
                {
                    BYTE* cl = clients + (size_t)i * CLIENT_STRIDE;
                    if (!SlotIsFree(cl, i)) continue;      // really free: no state, no userinfo, no address, not ours
                    g_lastSpawnTime = now;
                    Log("addtestclient: auto test client %d (live %d/%d, svs.time %d)", ++g_autoSpawned, liveBots + 1, target, now);
                    DoManualConnect(i);
                    break;
                }
            }
            else if (liveBots > target)
            {
                // botfill (the humans-aware fill): a human took a seat -> drop ONE bot (the highest
                // slot, deterministic), one per second. The drop is the PROVEN reclaim primitive
                // (game thread, brute client_t reset) - deliberately NOT the GSC kick(entnum):
                // a GSC kick inside the running VM killed the kicked bot's script threads mid-frame
                // and corrupted the VM cursor (live: 0x4DECA6 crash on the first human join).
                int kickSlot = -1;
                for (int i = maxc - 1; i >= 0; i--)
                {
                    if (!g_isBot[i]) continue;
                    BYTE* cl = clients + (size_t)i * CLIENT_STRIDE;
                    if (*(int*)cl == 0) { continue; }   // already gone
                    kickSlot = i;
                    break;
                }
                if (kickSlot >= 0 && now - g_lastSpawnTime > 1000)
                {
                    BYTE* cl = clients + (size_t)kickSlot * CLIENT_STRIDE;
                    g_lastSpawnTime = now;
                    Log("addtestclient: botfill drop slot %d (live %d > target %d, humans on)", kickSlot, liveBots, target);
                    BotCmd_ClearSlot(kickSlot); InterlockedExchange(&g_botNeedsEnter[kickSlot], 0); InterlockedExchange(&g_isBot[kickSlot], 0); BotReleaseName(kickSlot);
                    memset(cl, 0, CLIENT_STRIDE);
                }
            }
        }
    }
}

static void __cdecl BotFrameHook(void)
{
    BotPump();
    ((BotFrameRawFn)g_botFrameStub)();
}

static void InstallBotFrameHook(void)
{
    BYTE* fn = (BYTE*)SV_BOT_FRAME;
    // prologue: 56 57 E8 rel32 (call FUN_004E9080). Copy the two pushes, re-emit the call
    // with a fixed-up relative address, then jump back to fn+7. Self-heal: never rewrite
    // while the bytes are already ours (frames execute through this every tick).
    static const int PLAIN = 2;       // 56 57
    static const int TOTAL = 7;       // 56 57 + E8 rel32
    LONG expectedRel = (LONG)((LONG_PTR)(void*)BotFrameHook - (LONG_PTR)(fn + 5));
    BYTE cur[8]; memcpy(cur, fn, 8);
    if (cur[0] == 0xE9 && *(LONG*)(fn + 1) == expectedRel)
        return;   // already ours
    memcpy(g_botFrameStub, fn, PLAIN);
    g_botFrameStub[PLAIN] = 0xE8;
    *(LONG*)(g_botFrameStub + PLAIN + 1) = (LONG)(0x4E9080L - ((LONG_PTR)(void*)g_botFrameStub + PLAIN + 5));
    *(LONG*)(g_botFrameStub + TOTAL) = 0xE9;   // jmp back to the instruction after the call
    *(LONG*)(g_botFrameStub + TOTAL + 1) = (LONG)((LONG_PTR)(fn + TOTAL) - ((LONG_PTR)(void*)g_botFrameStub + TOTAL + 5));
    DWORD op; VirtualProtect(g_botFrameStub, sizeof(g_botFrameStub), PAGE_EXECUTE_READWRITE, &op);
    VirtualProtect(fn, TOTAL, PAGE_EXECUTE_READWRITE, &op);
    fn[0] = 0xE9;
    *(LONG*)(fn + 1) = expectedRel;
    memset(fn + 5, 0x90, TOTAL - 5);
    VirtualProtect(fn, TOTAL, op, &op);
    { static LONG installs = 0; if (InterlockedIncrement(&installs) == 1) Log("addtestclient: SV_BotFrame hook installed (connect executor)"); }
}

// The builtin handler: void __cdecl (void). Claims a free slot; the connect itself is
// deferred to the SV_BotFrame hook. Returns the new player's entity once it is active.
void __cdecl GscAddTestClient(void)
{
    // IMPORTANT: the engine/Tekno ALSO routes the server-frame init site (call site 0x49F613,
    // original target 0x47B700 = this table slot) through this handler - outside any GSC call
    // (VM depth == 0). Touching the VM there (numParams / Scr_AddEntity) corrupts the VM and
    // crashes the next frame. Behave as the original bare `ret` stub whenever there is no
    // active script call: vmDepth (0x1F3BB7C) == 0.
    if (*(int*)0x1F3BB7C == 0) return;

    BYTE* clients = (BYTE*)SVS_CLIENTS;
    int maxc = *(int*)SVS_MAXCLIENTS;
    if (maxc <= 0 || maxc > 64) maxc = 18;

    // Cap: once BOT_LIMIT bot slots are alive, return the first live bot instead of
    // creating another (GSC calls this every tick; level.players only lists spawned bots).
    int liveBots = 0, firstBot = -1, pending = -1;
    for (int i = 0; i < maxc; i++)
    {
        if (!g_isBot[i]) continue;
        int st = *(int*)(clients + (size_t)i * CLIENT_STRIDE);
        if (st == 0) { g_isBot[i] = 0; BotReleaseName(i); continue; }   // dropped
        if (st == 3 || st == 1) { pending = i; continue; }         // waiting for the deferred EnterWorld
        liveBots++; if (firstBot < 0) firstBot = i;
    }
    if (g_botPendingClaim >= 0) { pending = g_botPendingClaim; }   // claimed, connect next frame
    // A slot that is still connecting has no gentity/gclient yet. Never hand it to GSC
    // (its fields would initialise gentity without a ps -> G_Damage recursion next frame).
    // Return undefined; Bot Warfare's add_bot() simply calls addtestclient again next tick.
    if (pending >= 0) { Log("addtestclient: slot %d still connecting -> undefined", pending); return; }
    // A bot that finished EnterWorld since our last call is what the caller is waiting for:
    // hand back the most recently activated one (it is not in level.bots yet - add_bot adds it).
    if (g_returnSlot >= 0 && g_isBot[g_returnSlot] && *(int*)(clients + (size_t)g_returnSlot * CLIENT_STRIDE) == 5)
    {
        // Make sure the VM stack is exactly as a builtin must leave it (numParams cleared
        // first, exactly one value pushed).
        int r = g_returnSlot; g_returnSlot = -1;
        *(DWORD*)0x1F3E418 = 0;
        ((ScrAddEntityFn)SCR_ADD_ENTITY)(r, 0);
        Log("addtestclient: returning freshly entered bot %d", r);
        return;
    }
    if (liveBots >= BOT_LIMIT)
    {
        if (firstBot >= 0) { *(DWORD*)0x1F3E418 = 0; ((ScrAddEntityFn)SCR_ADD_ENTITY)(firstBot, 0); }
        return;
    }

    for (int i = 0; i < maxc; i++)
    {
        BYTE* cl = clients + (size_t)i * CLIENT_STRIDE;
        if (!SlotIsFree(cl, i)) continue;      // really free: no state, no userinfo, no address, not ours

        // Claim only. NOTHING else happens inside the VM: the engine connect path
        // (SV_DirectConnect -> SV_ClientBegin -> GSC connect callbacks) must run on the
        // game thread outside any VM call - the SV_BotFrame hook does it next frame.
        InterlockedExchange(&g_botPendingClaim, i);
        Log("addtestclient: claimed free slot %d for connect (deferred to SV_BotFrame)", i);
        // No return value yet: the slot has no gentity/gclient until the connect has run.
        // Bot Warfare's add_bot() sees undefined and calls again on its next tick, at which
        // point the "pending" check at the top hands back the freshly entered entity.
        return;
    }
    Log("addtestclient: no free slot (max %d)", maxc);
    // return undefined: push nothing
}

// Replace the stub in the builtin table once the engine has filled it.
int InstallAddTestClientHook(void)
{
    // conditional write (hardening R2): the poll calls this ~once a second forever; a VirtualProtect
    // + write of the same value every time is churn the engine's table-rebuild window does not need
    DWORD* slot = (DWORD*)(GSC_BUILTIN_TABLE + GSC_ID_ADDTESTCLIENT * 4);
    if (*slot != (DWORD)(void*)GscAddTestClient)
    {
        DWORD op; VirtualProtect(slot, 4, PAGE_READWRITE, &op);
        *slot = (DWORD)(void*)GscAddTestClient;
        VirtualProtect(slot, 4, op, &op);
    }
    { extern void BotCmd_Reassert(void); BotCmd_Reassert(); }
    InstallBotFrameHook();   // per-frame pump host (SV_BotFrame ticks every frame; the load
                             // crash it showed earlier only happened with GSC pairs present)
    return (int)*slot;
}

// Dump the engine's canonical-string table (SL) once, so pack_gsc.py can pre-resolve far-call
// targets to the live slot numbers. SL layout (Ghidra FUN_004d6da0): table base =
// *(int*)0x1BF84CC; entry[slot] = *(int*)(base + 4 + slot*4) = offset of the string at
// base + 0x3FFF + offset. Runs on the hook thread (read-only walk).
void DumpStringList(void)
{
    char* base = *(char**)0x1BF84CC;
    Log("SL dump: base=0x%08X", (unsigned)(ULONG_PTR)base);
    if (!base) return;
    char path[MAX_PATH]; _snprintf(path, sizeof(path) - 1, "%s\\sl_dump.txt", g_root); path[sizeof(path)-1] = 0;
    HANDLE h = CreateFileA(path, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, 0, NULL);
    Log("SL dump: CreateFile(%s) -> %p", path, (void*)h);
    if (h == INVALID_HANDLE_VALUE) return;
    char line[600]; int n; DWORD w; int cnt = 0;
    for (int slot = 1; slot < 0xFFF; slot++)
    {
        int off = *(int*)(base + 4 + (size_t)slot * 4);
        if (off <= 0 || off > 0x3FFF) continue;
        const char* str = base + 0x3FFF + off;
        if (!str[0]) continue;
        n = _snprintf(line, sizeof(line) - 1, "%d\t%s\r\n", slot, str); line[sizeof(line)-1] = 0;
        if (n > 0) WriteFile(h, line, n, &w, NULL);
        cnt++;
    }
    CloseHandle(h);
    Log("SL dump: %d strings", cnt);
}

// second dump once the map is up (all stock scripts loaded): this is the one pack_gsc.py uses.
// The real string list is the SL at 0x1CBB980 (Ghidra FUN_004d7d70): entry[id] = { int refcnt;
// char* str; int len } (12 bytes), id is what far-call targets carry after "%d" canonicalisation.
void DumpStringListLate(void)
{
    // FF string list (Ghidra FUN_004d7990): *(int*)0x1CBB980 + 4 + id*0xC = inline char[] (<= 8 bytes
    // fit; longer names live elsewhere - we just dump what is there, id -> string).
    char path[MAX_PATH]; _snprintf(path, sizeof(path) - 1, "%s\\sl_ff.txt", g_root); path[sizeof(path)-1] = 0;
    HANDLE h = CreateFileA(path, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return;
    typedef const char* (__cdecl *NameFn)(int id);
    NameFn NameOf = (NameFn)0x4D7990;
    char line[600]; int n; DWORD w; int cnt = 0;
    for (int id = 1; id < 0x7FFF; id++)
    {
        __try
        {
            const char* str = NameOf(id);
            if (!str || (ULONG_PTR)str < 0x400000 || (ULONG_PTR)str > 0x7FFFFFFF) continue;
            if (!str[0] || (unsigned char)str[0] < 0x20) continue;
            n = _snprintf(line, sizeof(line) - 1, "%d\t%s\r\n", id, str); line[sizeof(line)-1] = 0;
            if (n > 0) WriteFile(h, line, n, &w, NULL);
            cnt++;
        }
        __except (EXCEPTION_EXECUTE_HANDLER) { }
    }
    CloseHandle(h);
    Log("SL(ff) dump: %d strings", cnt);
}

void DumpStringListLate_old(void)
{
    char* base = *(char**)0x1BF84CC;
    if (!base) return;
    char path[MAX_PATH]; _snprintf(path, sizeof(path) - 1, "%s\\sl_dump.txt", g_root); path[sizeof(path)-1] = 0;
    HANDLE h = CreateFileA(path, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, 0, NULL);
    Log("SL dump (late): CreateFile(%s)", path);
    if (h == INVALID_HANDLE_VALUE) return;
    char line[600]; int n; DWORD w; int cnt = 0;
    for (int slot = 1; slot < 0xFFF; slot++)
    {
        int off = *(int*)(base + 4 + (size_t)slot * 4);
        if (off <= 0 || off > 0x3FFF) continue;
        const char* str = base + 0x3FFF + off;
        if (!str[0]) continue;
        n = _snprintf(line, sizeof(line) - 1, "%d\t%s\r\n", slot, str); line[sizeof(line)-1] = 0;
        if (n > 0) WriteFile(h, line, n, &w, NULL);
        cnt++;
    }
    CloseHandle(h);
    Log("SL dump (late): %d strings", cnt);
}
