// botcmd.c - Tekno port of Plutonium's bot built-ins (what Bot Warfare drives its bots with).
//
// Bot Warfare calls, on the bot entity:  self botaction("+attack"), self botstop(),
// self botmovement(fwd, right), self botangles(pitch, yaw, roll),
// self botremoteangles(pitch, yaw), self botmeleeparams(ent, dist), self botisclientvisible(e)
// Each call feeds a per-bot BotCmd block; SV_BotUsercmd (0x4EC5F0) then builds the frame's
// usercmd from that block instead of the engine's random test-client input.
#include <windows.h>
#include <stdio.h>
#include "hook_core.h"

#define SV_BOT_USERCMD 0x4EC5F0
#define SV_EXEC_USERCMD 0x4E7760
#define SVS_CLIENTS 0x049EB690
#define SVS_TIME 0x049EB680
static void InstallCheckTimeoutsHook(void);
#define G_ENTITIES 0x018FBB28
#define ENT_STRIDE 0x274
#define CLIENT_STRIDE 0x78688
#define MAX_BOTS 64
#define GSC_BUILTIN_TABLE 0x1BF84E4
#define GSC_ID_ADDTESTCLIENT 331   // the real addtestclient builtin (addtestclient.c owns the handler)
#define GSC_ID_SETRANK  364   // method, Tekno stub -> self setrank("botaction", ...)
#define GSC_ID_SETARCHIVE 333   // function, Tekno stub -> setarchive("printconsole", s)
static void __cdecl GscBotDispatch(void);
#define GSC_METHOD_TABLE 0x1BF84E4   // methods live in the SAME table (A[363]=iprintlnbold handler proves it)
extern void GscAddTestClient(void);   // addtestclient.c (non-static since hardening R3): slot 331 re-asserts with the others

// --- VM API (Ghidra: FUN_004de1b0 / 004dd9a0 / 004dd930 / 004ddb70 / 004ddd10 -> 004a6750) ---
typedef int  (__cdecl *Scr_GetNumParamFn)(void);
typedef int  (__cdecl *Scr_GetIntFn)(int param);
typedef float (__cdecl *Scr_GetFloatFn)(int param);
typedef const char* (__cdecl *Scr_GetStringFn)(int param);
typedef void* (__cdecl *Scr_GetEntityFn)(int param);       // returns gentity_t*
#define Scr_GetNumParam() ((Scr_GetNumParamFn)0x4DE1B0)()
#define Scr_GetInt(p) (SCR_GET_TYPE(p) == 6 ? ((Scr_GetIntFn)0x4DD7B0)(p) : (Log("botcmd: BAD TYPE int@%d type=%d op=%s", p, SCR_GET_TYPE(p), op), 0))   // type 6 = int (Ghidra Scr_AddInt 0x4DE1C0 stores 6); Scr_GetInt = 0x4DD7B0
#define Scr_GetFloat(p) (SCR_GET_TYPE(p) == 5 ? ((Scr_GetFloatFn)0x4DD930)(p) : (Log("botcmd: BAD TYPE float@%d type=%d op=%s", p, SCR_GET_TYPE(p), op), 0.0f))   // type 5 = float
#define Scr_GetString(p) ((Scr_GetStringFn)0x4DDB70)(p)
#define Scr_GetEntity(p) ((Scr_GetEntityFn)0x4A6750)(p)
#define SCR_GET_TYPE(p) ((int (__cdecl *)(int))0x4DE060)(p)
// GSC ints (type 6) and floats (type 5) alike - the script passes plain literals to botangles
// TYPE-SAFE string read. Scr_GetString on a non-string raises a VM type error -> longjmp -> the
// VM cursor is left corrupted -> AV on the next opcode fetch at 0x4DECA6 ("movzx eax, byte [esi]"),
// which is the 0xc0000005 the Windows Application log recorded for every "silent" server death
// tonight (00:31:56 on a human player's round, 00:16:31, 00:00:09). GSC builds log lines as
// "text" + expr and a single undefined/entity in expr yields a non-string value. Every string
// argument of the dispatcher goes through this: type 2 = string, anything else reads as NULL.
static const char* Scr_Str(int p) { return SCR_GET_TYPE(p) == 2 ? ((Scr_GetStringFn)0x4DDB70)(p) : NULL; }
static float Scr_Num(int p) { int t = SCR_GET_TYPE(p); if (t == 5) return ((Scr_GetFloatFn)0x4DD930)(p); if (t == 6) return (float)((Scr_GetIntFn)0x4DD7B0)(p); return 0.0f; }

typedef struct {
    volatile LONG active;
    volatile LONG anglesActive;   // hang7: script aim sent at least one botangles - write ucmd view angles
    int buttons;
    int pulse;          // bits set for exactly one SV_ExecUsercmd pass (stance toggles / jump), then auto-cleared
    int pitch, yaw, roll;
    int forward, right;
    int remotePitch, remoteYaw;
    int meleeTarget, meleeDist;
    char weapon[64];    // setarchive("botweapon", slot, name): weapon to hold, resolved to an index in the SV_ExecUsercmd hook
    volatile LONG weaponPending;
    int weaponIdx;      // 0 = not resolved yet, <0 = not found, >0 = weapon index
    int weaponFrames;   // frames the request has been written into the cmd for (hold, see WEAPON SELECT)
} BotCmd;
static BotCmd g_cmd[MAX_BOTS];
static LONG g_logCalls = 0;

// --- WEAPON SELECT (rizin, tools/rizin_weaponselect.log) --------------------------------------------
// The engine switches weapons from the USERCMD, not from GSC. Per-frame weapon update 0x42C0xx: PM_CheckWeaponSwitch 0x427FF0
//   0x428163  mov eax,[esi+0x370]   ps.weapon
//   0x428169  mov ecx,[edi+0x18]   pm->cmd.weapon (= cmd+0x14, pm->cmd is at pm+4)
//   0x42816c  cmp eax,ecx ; jnz    different -> (0x428180 cmd.weapon != 0) -> (0x428188 call 0x42E530: valid index + slot)
//   0x428271  call 0x426FA0        PM_BeginWeaponChange: weaponstate (+0x24C) = 3/4 (0x427111), putaway event
// and, the SAME frame, the state dispatcher 0x42BBF0 (states 3,4,5 -> 0x42BCC1) runs the commit 0x4274D0:
//   0x42756C  mov [esi+0x370],ebx  ps.weapon = cmd.weapon (ebx = pm->cmd.weapon, 0x4274F0/0x427516), then the raise events.
// GSC gets "weapon_change" from the detector 0x489960 (ps.weapon != ps+0x3720 -> 0x489A53 Scr_Notify) - no bot-specific gate there.
// A human client writes cmd+0x14 = its weaponSelect EVERY frame (iw5mp.exe 0x5B0245; +actionslot 4 -> 0x5033B0 -> 0x54FDE4), and
// that is what a bot must copy: begin and commit run in the same frame, but PM_CheckWeaponSwitch RETURNS EARLY in reload/melee/
// states 0xD..0x15,0x1D,0x1E (0x42802B..0x428060) and drops a request that arrives then, and a request issued mid-switch is
// overwritten by the stock seeding (cmd+0x14 = ps.weapon) next frame. So the request is HELD (cmd+0x14 = index every frame) until
// ps.weapon == index, max WEAPON_SELECT_FRAMES; WEAPON_SELECT_FRAMES 1 turns it back into the one-frame pulse it was specified as.
// Why not GSC switchtoweapon (0x47D3F0): it writes ps.weapon directly (0x47D482) but only if the weapon is in the inventory
// ps[0x274+slot*4] (0x47D452..0x47D463) - otherwise 0x47D466 longjmps the script thread (0x4DC680) and nothing changes. The
// client path has NO such check (only the index/slot validity 0x42E530), so botweapon only LOGS the inventory state (it is the
// diagnostic for that GSC miss) and proceeds like a client would; the GSC weapon_change handler owns the take-away logic.
// Wiring: switching BACK to the primary after the killstreak must also go through setarchive("botweapon", slot, "<primary>").
#define UC_WEAPON               0x14     // int weapon (24 bits on the wire: server 0x4D0389..0x4D03B8, client 0x4404D8..0x4404FE)
#define PS_WEAPON               0x0370   // gclient (= playerState, pm->ps) + 0x370: current weapon (0x4CFC87, 0x42756C, 0x489976)
#define PS_WEAPON_SLOTS         0x0274   // gclient + 0x274: int[15] weapon index per slot = the inventory (0x47D452, 0x489985)
#define PS_WEAPON_SLOT_COUNT    15
#define GENTITY_CLIENT          0x158    // gentity + 0x158 = gclient (ClientThink 0x47647E/0x476484)
#define WEAPON_SELECT_FRAMES    100      // give up after 100 frames (2 s at sv_fps 50)
// 0x4AC730 int __cdecl G_GetWeaponIndexForName(const char* name): the lookup the GSC builtin itself uses (0x47D42B). Handles the
// "alt_" / "iw5_" prefixes, "none" -> 0, unknown -> 0 (the plain loop is 0x42DB60). cdecl, name at [esp+4], returns the weapon index.
typedef int (__cdecl *GetWeaponIndexForNameFn)(const char* name);
#define G_GetWeaponIndexForName ((GetWeaponIndexForNameFn)0x4AC730)
static int ResolveWeaponIndex(const char* name)
{
    if (!name || !name[0] || IsBadStringPtrA(name, 64) || IsBadCodePtr((FARPROC)G_GetWeaponIndexForName)) return -1;
    __try { return G_GetWeaponIndexForName(name); }
    __except (EXCEPTION_EXECUTE_HANDLER) { Log("botcmd: G_GetWeaponIndexForName(\"%s\") faulted", name); return -1; }
}
// same condition the GSC builtin applies (0x47D452..0x47D463): the weapon sits in one of the 15 inventory slots. Informational
// only here (logged), the engine's own client path never checks it.
static int BotOwnsWeapon(BYTE* gc, int idx)
{
    if (!gc || IsBadReadPtr(gc, PS_WEAPON_SLOTS + PS_WEAPON_SLOT_COUNT * 4)) return 0;
    int* slots = (int*)(gc + PS_WEAPON_SLOTS);
    for (int i = 0; i < PS_WEAPON_SLOT_COUNT; i++) if (slots[i] == idx) return 1;
    return 0;
}
static BYTE* BotClient(int num)
{
    BYTE* ge = (BYTE*)G_ENTITIES + (size_t)num * ENT_STRIDE;
    if (IsBadReadPtr(ge + GENTITY_CLIENT, 4)) return NULL;
    BYTE* gc = *(BYTE**)(ge + GENTITY_CLIENT);
    return (gc && !IsBadReadPtr(gc, 0x400)) ? gc : NULL;
}
static void RequestWeapon(BotCmd* c, int slot, const char* name)
{
    if (!name) { Log("botcmd: botweapon slot %d: the weapon name must be a string", slot); return; }
    lstrcpynA(c->weapon, name, sizeof(c->weapon));
    c->weaponIdx = 0; c->weaponFrames = 0; c->weaponPending = 1; c->active = 1;
}

// --- IW5 usercmd button masks, every one CONFIRMED statically in iw5mp_server.exe 1.4.382 (rizin) ---
// The 44-byte usercmd_t as the engine consumes it (pmove_t has it embedded at pm+4, SV_ExecUsercmd copies
// it to client+0x20E94 and 0x476460 -> 0x4E9030 to gclient+0x333C). Full wire layout in tools/rizin_weaponselect.log:
//   +0x00 serverTime   +0x04 buttons   +0x08/+0x0C/+0x10 angles (ints, 16-bit deltas on the wire)
//   +0x14 int weapon   (what the client wants to hold; stock bot cmd: [gclient+0x370] = ps.weapon, 0x4EC643)
//   +0x18 int offHandIndex (0x4D03BB..0x4D03F4 / 0x440506)
//   +0x1C forwardmove  +0x1D rightmove  (signed chars)   +0x1E int16 (zoom word, read only when buttons&0x8000000: 0x4D04B5..0x4D04C6 / 0x42C130 - never read as an upmove byte)
//   +0x20 word melee target (buttons&4: 0x4D0486)  +0x23/+0x24/+0x25 killstreak location xyz (buttons&0x10000: 0x4D03F9..0x4D0426)
//   +0x26..+0x2A 5 bytes (buttons&0x100000: 0x4D0432..0x4D047D)
// buttons = cmd+0x04, not cmd+0x08 as the old note here claimed:
//   SV_ExecUsercmd 0x4E7765  mov eax,[ebx]; sub eax,svs.time; cmp eax,0x4E20  -> [cmd+0] is serverTime
//   SV_BotUsercmd 0x4EC76B   lea eax,[esp+4] hands the cmd to SV_ExecUsercmd; esp there is S0-4 (pinned by
//                            push esi 0x4EC600 / pop esi 0x4EC77D and sub/add esp,0x2C), so its
//                            "or dword [esp+8],imm" at 0x4EC68C/0x4EC6AF/0x4EC6BF is cmd+0x04 = buttons
//   Pmove 0x421540            "and dword [ebx+8],0x1300" with cmd at pm+4 -> cmd+4
//   ClientThink_real 0x475C91 mov eax,[gclient+0x3340] (= pers.cmd gclient+0x333C + 4) -> old/pressed logic
//   0x475D17 "test dword [ebp+0x10],esi" (ebp = gclient) is NOT a button test. Buttons written to +0x08
//   went into angles[0]; the "+attack works" result at 4e66e04 was the stock generator's attack.
//
//   verb           mask      confirming instruction (address: instruction)
//   attack         0x00001   0x4EC68C: or dword [esp+8], 0x01   (stock bot, gated by testClients_doAttack
//                         0x4EC680, dvar desc "Testclients will use the attack button"); PM: 0x429433:
//                         test byte [ebx+8], 0x01 -> weaponState 0x16 (firing)
//   sprint         0x00002   0x41B38C: test al, 0x02   (al = pm->cmd.buttons loaded 0x41B389; the sprint
//                         START in 0x41B220 additionally needs forwardmove > 0x69 (0x41B169) and
//                         buttons&0xCC35 == 0 (0x41B10E); start sets pm_flags |= 0x4000 at 0x41B405).
//                         0x41B0E3 / 0x41B22D / 0x41B270: test byte [pm+8], 0x02 (sprintButtonUpRequired).
//                         The server treats it as an edge-triggered TOGGLE: a NEW press while sprinting
//                         ends the sprint (0x41B331 oldcmd, 0x41B33B test dl,0x02), releasing it does not.
//   reload         0x00010   0x42ACC7: test byte [ecx+8], 0x10  (ecx = pmove_t, PM_Weapon 0x42AC50: the weapon
//                         reload request). 0x20, which the old table called "reload", is USERELOAD (next row): the
//                         stock testclients OR 0x20 at 0x4EC6AF (testClients_doReload) but no pmove code reads it.
//                         client: "+reload" (pool idx 61) -> kbutton k21 -> 0x5B0134 or dword [edi+4], 0x10 (R key).
//   usereload      0x00020   a separate bit, NOT an alias of reload: GSC useButtonPressed 0x47A006: test dl, 0x28
//                         (use|usereload), hold-use 0x4AE767: test byte [eax+0x35dc], 0x28 / 0x4AE7A3: test byte
//                         [ecx+0x35d4], 0x28; 0x4EC6AF: or dword [esp+8], 0x20 (testClients_doReload). No pmove
//                         consumer: it counts as USE for scripts, it does not reload the weapon by itself.
//                         client: "+usereload" (idx 11) -> k22 -> 0x5B014E or dword [edi+4], 0x20.
//   use / activate 0x00008   GSC useButtonPressed 0x47A006: test dl, 0x28 (dl = [gclient+0x35E0] | [gclient+0x35D4]);
//                         hold-use 0x4AE767/0x4AE7A3 (test ..., 0x28 -> 0x4AE560 / 0x4AE670); ClientThink edge
//                         special case 0x475EBB and eax, 0xffbfffd7 / 0x475ED2 test ecx, 0x400028. Plant/defuse/
//                         capture are GSC-driven off useButtonPressed, so this is the bit they need.
//                         client: "+activate" (idx 59) -> k20 -> 0x5B011A or dword [edi+4], 0x08 (F key).
//   melee         0x00004   0x42B5D9: mov al, 4; 0x42B5DB: test byte [ecx+8], al  (ecx = pmove_t, buttons);
//                         0x42B5E4: test byte [ecx+0x34], al (must be a NEW press vs oldcmd) -> 0x42B6AB call
//                         0x42B2B0 (melee start); GSC meleeButtonPressed 0x47A136: test dl, 0x4; G-side edge
//                         0x475CD6: test cl, 0x4 -> 0x47F1E0. The old "melee 0x400" was WRONG (0x400 = gostand).
//                         client: "+melee" (idx 3) -> k19 -> 0x5B0100 or dword [edi+4], 0x4.
//   prone          0x00100   0x41D4AE: mov eax, [ebp+8]; 0x41D4B1: test eax, 0x100 -> 0x41D4C3 call 0x41CE90 (can-prone)
//                         -> 0x41D4CC..0x41D4D4 pm_flags = (pm_flags & ~2) | 1 (bit 0 = PRONE, viewheight 0x0B
//                         at 0x41D759); blocked -> 0x419FD0(6|7, 3, ps) = EV_STANCE_FORCE_STAND/CROUCH param 3
//                         (eventnames[] 0x789720: 6/7/8 = EV_STANCE_FORCE_STAND/CROUCH/PRONE). The old "gostand
//                         0x100" was this PRONE bit (the "jump event" read at 0x41D4FB was a stance event).
//                         client: "+prone" (idx 63) -> k23 -> 0x5B0168 or dword [edi+4], 0x100.
//   gostand        0x00400   PM_CheckJump 0x414810: 0x41484F mov eax, [ebp+8]; 0x414852: test eax, 0x400;
//                         0x414859: test dword [ebp+0x34], 0x400 (edge vs oldcmd) -> 0x4148BC call 0x4147D0 =
//                         push 0x73 = EV_JUMP (115, eventnames[] 0x7898EC). Edge-triggered: holding it does not
//                         re-jump; needs 500 ms since ps+0x7C, stance = stand (0x41AF90) and ground.
//                         client: "+gostand" (idx 31) -> k12 then k10 -> 0x5B01A2 or dword [edi+4], 0x400 (SPACE).
//   gocrouch       0x00200   0x4EC6BF: or dword [esp+8], 0x200  (gated by testClients_doCrouch 0x4EC6B4, desc
//                         "...will use the crouch button"); stance code 0x41D514: test eax, 0x200 -> 0x41D5BA..0x41D5D1
//                         pm_flags |= 2 (bit 1 = DUCKED, viewheight 0x28). NOT a server-side toggle: see the
//                         pulse note under the table.
//                         client: no "+gocrouch" exists; "togglecrouch"/"gocrouch" latch 1 holds 0x200 (0x5AFA4B).
//   holdbreath     0x02000   0x425F34: test dword [ebp+8], 0x2000 (ebp = pmove_t) -> 0x425F3E call 0x42E3C0 /
//                         0x425F4B call 0x42E4A0 (breath state; weapFlags 0x8000 is the breath-held flag).
//                         client: "+holdbreath" (idx 57) -> k15 -> 0x5B008C or dword [edi+4], 0x2000.
//   ads            0x00800   0x41F381: test dword [eax+8], 0x800 (eax = pmove_t); G side 0x475CEA mov esi,0x800 /
//                         0x475D00 test esi,eax (pressed alongside attack); release 0x42A4B8 test [edi+0x34],0x800
//   frag           0x04000   0x42BA04: mov edi, 0x4000; 0x42BA6C: mov eax,[ebx+8]; 0x42BA6F: test edi,eax;
//                         0x42BA73: test [ebx+0x34],edi (edge vs oldcmd->buttons); 0x42BA78: edi = [ps+0x368]
//                         = weapCommon.offhandPrimary (lethal grenade). Held = cook, release = throw.
//   smoke / flash  0x08000   0x42BA80: test eax, 0x8000; 0x42BA87: test [ebx+0x34],0x8000 (edge);
//                         0x42BA90: edi = [ps+0x36C] = weapCommon.offhandSecondary (tactical grenade).
//                         The engine has no "+flash" verb: a flashbang is the tactical slot, so +flash aliases it.
// Part 2 (tools/rizin_masks2.log) resolved all of the previously unmapped verbs with engine instructions AND the
// client binding table (iw5mp.exe: command pool 0x8AF1E0, dispatcher 0x535540 `jmp [0x535FDC+(idx-1)*4]`, CL_FinishMove
// 0x5B0050 `if (kbutton.active || wasPressed) cmd->buttons |= BIT`). Not verbs, left unmapped: the game-side pressed
// bits 0x10000/0x20000 are killstreak location confirm/cancel (0x475F0D/0x476015 -> Scr_Notify "confirm_location"/
// "cancel_location"), 0x40000 is the client toggle-ads latch, 0x80000/0x800000/0x100000 the remote-control
// move/freeze pair, 0x200000 a third offhand button, 0x8000000 changezoom, 0x1000 the client forced-stance flag.
// Movement verbs (forward/back/...) are not buttons at all: movement is the +0x1C/+0x1D move bytes (botmovement).
#define BTN_ATTACK      0x00000001
#define BTN_SPRINT      0x00000002
#define BTN_MELEE        0x00000004
#define BTN_USE         0x00000008
#define BTN_RELOAD      0x00000010
#define BTN_USERELOAD   0x00000020
#define BTN_PRONE       0x00000100
#define BTN_CROUCH      0x00000200
#define BTN_GOSTAND     0x00000400
#define BTN_ADS         0x00000800
#define BTN_HOLDBREATH  0x00002000
#define BTN_FRAG        0x00004000
#define BTN_SMOKE       0x00008000

// "+x" sets the bit, "-x" clears it. Pulse verbs (p = 1) are one-shot presses: the bit is set for exactly ONE
// SV_ExecUsercmd pass and auto-cleared afterwards. Only gostand is a pulse: PM_CheckJump 0x414859 is edge-triggered
// (a held 0x400 is cleared without re-jumping), so a one-frame press is one jump.
// gocrouch / goprone are NOT pulses: the server treats 0x200 and 0x100 as HELD bits (level, not toggle). The stance
// code ducks/prones while the bit is set and stands the player back up the moment it is released with no other stance
// bit held (0x41D5DA..0x41D62E prone->stand, 0x41D69E..0x41D6EB crouch->stand, both tracing for head room); the
// "toggle" is a client-side latch (togglecrouch/toggleprone keep the bit set and +gostand clears the latch,
// iw5mp.exe 0x5AFA10). A one-frame pulse only ducks for one frame. "+gocrouch" therefore stays crouched until
// "-gocrouch" (same for prone); to stand up release the stance bit, or jump with "+gostand" (which itself needs
// stance = stand, 0x414843, so release the stance bit first).
static int ButtonBit(const char* name, int* pulse)
{
    struct { const char* n; int b; int p; } T[] = {
        {"attack", BTN_ATTACK, 0}, {"melee", BTN_MELEE, 0}, {"ads", BTN_ADS, 0},
        {"reload", BTN_RELOAD, 0}, {"usereload", BTN_USERELOAD, 0},
        {"use", BTN_USE, 0}, {"activate", BTN_USE, 0},
        {"holdbreath", BTN_HOLDBREATH, 0},
        {"frag", BTN_FRAG, 0}, {"smoke", BTN_SMOKE, 0}, {"flash", BTN_SMOKE, 0},
        {"sprint", BTN_SPRINT, 0}, {"speed", BTN_SPRINT, 0},
        {"gostand", BTN_GOSTAND, 1}, {"gocrouch", BTN_CROUCH, 0}, {"goprone", BTN_PRONE, 0}, {"prone", BTN_PRONE, 0}, {"crouch", BTN_CROUCH, 0},
    };
    *pulse = 0;
    for (int i = 0; i < sizeof(T) / sizeof(T[0]); i++) if (!_stricmp(name, T[i].n)) { *pulse = T[i].p; return T[i].b; }
    { static LONG s_unk = 0; if (InterlockedIncrement(&s_unk) <= 10) Log("botcmd: verb '%s' has no confirmed engine mask - ignored", name); }
    return 0;
}

// one place for both dispatcher paths (function slot + method slot)
static void ApplyAction(BotCmd* c, const char* a)
{
    int pulse; int bit = ButtonBit(a[0] == '+' || a[0] == '-' ? a + 1 : a, &pulse);
    if (!bit) return;
    if (a[0] == '-') { c->buttons &= ~bit; c->pulse &= ~bit; }
    else { c->buttons |= bit; if (pulse) c->pulse |= bit; }
}

// self = the entity slot right after the explicit params (GSC method convention in IW5 VM)
static int SelfNumSafe(void)
{
    int np = Scr_GetNumParam();
    // the slot after the params is only an entity for METHOD calls; for plain function calls it is
    // not ours to read. Probe the VM type first (1 = object), then the object class: only a real
    // entity (class 0x15, see Scr_GetEntity 0x4DDD10) is a bot; "level" is class 0.
    // Read the type word straight from the VM stack slot (Ghidra: type = *(DWORD*)(stackTop - 8*(i+1) + 4)).
    // Scr_GetType (0x4DE060) raises a VM error (longjmp) when i >= numParams, and the self slot of a
    // METHOD call IS index numParams - so calling it there killed the calling thread every time
    // (-> corrupted VM cursor -> crash 0xDECA6 on the next opcode fetch).
    {
        DWORD top = *(DWORD*)0x1F3E410;
        DWORD t = *(DWORD*)(top - 8 * (np + 1) + 4);
        if (t != 1) return -1;
    }
    typedef int (__cdecl *Scr_GetObjClassFn)(int);
    int id = ((int (__cdecl *)(int))0x4DD9A0)(np);          // object id
    if (((Scr_GetObjClassFn)0x4D9350)(id) != 0x15) return -1;
    void* ge = Scr_GetEntity(np);
    if (!ge) return -1;
    return (int)(((BYTE*)ge - (BYTE*)G_ENTITIES) / ENT_STRIDE);
}

static int SelfNum(void) { return SelfNumSafe(); }
static BotCmd* Self(void) { int n = SelfNum(); return (n >= 0 && n < MAX_BOTS) ? &g_cmd[n] : NULL; }

// botisclientvisible(ent) - Bot Warfare uses it as an optional perf hint; always say "visible".
typedef void (__cdecl *Scr_AddIntFn)(int v);
static void __cdecl GscBotIsClientVisible(void) { ((Scr_AddIntFn)0x4DE3A0)(1); }

// --- SV_BotUsercmd hook -----------------------------------------------------------------
typedef void (__cdecl *SvBotUsercmdFn)(void* client);
typedef void (__cdecl *SvExecUsercmdFn)(void* client, void* cmd);
static BYTE g_stub[32];

// Deferred EnterWorld: addtestclient() runs INSIDE the VM (a GSC builtin). Calling
// SV_ClientEnterWorld from there re-enters the VM (ClientConnect/ClientSpawn are GSC) and the
// engine's single VM frame gets corrupted (AV at 0x4DECA6 on the next opcode fetch). So the
// builtin only prepares the slot (state 3) and flags it. SV_BotUsercmd is called by SV_BotFrame
// (FUN_004EC790, from SV_Frame) for every client with state != 0, on the game thread outside any
// VM call - that is where the deferred EnterWorld happens.
extern volatile LONG g_botNeedsEnter[64];
extern LONG g_isBot[64];
typedef void* (__cdecl *EnterWorldRawFn)(void* client, const char* userinfo);
typedef const char* (__cdecl *ClientBeginRawFn)(int clientNum, unsigned short seq);
#define CL_STATE_HERE 0
#define SVS_MAXCLIENTS 0x049EB68C
// SV_BotUsercmd receives its client in EDI (register convention: prologue CMP [EDI+0x21424],0),
// so a cdecl hook cannot read it from the stack. A naked gate moves EDI -> [ESP+4] and tail-calls
// the body; the body then calls the original through the trampoline with EDI preserved.
static void __cdecl SvBotUsercmdBody(void* client);
static void __declspec(naked) SvBotUsercmdGate(void)
{
    __asm
    {
        push ebp
        mov  ebp, esp
        push edi                     // arg
        call SvBotUsercmdBody
        add  esp, 4
        pop  ebp
        ret
    }
}
static LONG g_botFrameLogs = 0;
static void __cdecl SvBotUsercmdBody(void* client)
{
    if (InterlockedIncrement(&g_botFrameLogs) < 6) Log("botcmd: SV_BotUsercmd client=%p (slot %d, state %d)", client, (int)(((BYTE*)client - (BYTE*)SVS_CLIENTS) / CLIENT_STRIDE), ((BYTE*)client >= (BYTE*)SVS_CLIENTS && (BYTE*)client < (BYTE*)SVS_CLIENTS + 64 * CLIENT_STRIDE) ? *(int*)client : -999);
    // The engine rebuilds the GSC builtin table on every FastFile (re)load, which wipes our three
    // dispatcher slots; re-assert them every frame (three compares when nothing changed).
    { DWORD* a = (DWORD*)(GSC_BUILTIN_TABLE + GSC_ID_ADDTESTCLIENT * 4); DWORD* m = (DWORD*)(GSC_BUILTIN_TABLE + GSC_ID_SETRANK * 4)   /* A[364]: the REAL method slot (the old 0x1BD8BF8+0x826C*4 address was 0x710 bytes past it -> our dispatcher never ran) */; DWORD* f = (DWORD*)(GSC_BUILTIN_TABLE + GSC_ID_SETARCHIVE * 4);
      if (*m != (DWORD)(void*)GscBotDispatch || *f != (DWORD)(void*)GscBotDispatch || *a != (DWORD)(void*)GscAddTestClient) { extern void BotCmd_Reassert(void); BotCmd_Reassert(); } }
    int num = (int)(((BYTE*)client - (BYTE*)SVS_CLIENTS) / CLIENT_STRIDE);
    if (num >= 0 && num < 64 && g_isBot[num])
    {
        BYTE* cl = (BYTE*)client; int st = *(int*)cl;
        // CS_CONFIGURING (3): SV_BotFrame hands the slot to us every frame (netchan type 0). Do the
        // deferred SV_ClientEnterWorld here - game thread, outside any VM call, exactly like the
        // stock engine does it one frame after "client_begin". Never feed usercmds to it before.
        // SV_BotFrame hands us every client with state != 0 and netchan type 0. Our claimed slots
        // come through here in two steps, one frame apart, both on the game thread outside the VM.
        if (st == 3)
        {
            Log("botcmd: st3 bot %d needs=%d vmdepth=%d vmcur=%08X", num, g_botNeedsEnter[num], *(int*)0x1F3BB7C, *(int*)0x1F3E3DC);
            // Two steps, one frame apart, both on the game thread outside the VM (stock timing).
            if (g_botNeedsEnter[num] == 2)
            {
                InterlockedExchange(&g_botNeedsEnter[num], 1);
                ((ClientBeginRawFn)0x477CA0)(num, 0);   // gclient + gentity, CS_CONFIGURING, notify "begin"
                Log("botcmd: ClientBegin bot %d from SV_BotUsercmd -> state %d", num, *(int*)cl);
            }
            else if (g_botNeedsEnter[num] == 1)
            {
                ((EnterWorldRawFn)0x4E6E10)(cl, (const char*)(cl + 0x670));
                InterlockedExchange(&g_botNeedsEnter[num], 0);
                Log("botcmd: EnterWorld bot %d from SV_BotUsercmd -> state %d", num, *(int*)cl);
            }
            return;
        }
        if (st != 5) return;
    }
    if (num < 0 || num >= MAX_BOTS || !g_cmd[num].active)
    {
        // "our input reaches them" (every 500th frame per slot goes to the log).
        // the trampoline's first instruction reads [EDI+0x21424]: EDI must be the client
        __asm { mov edi, client }
        ((SvBotUsercmdFn)g_stub)(client);
        return;
    }
    // Steering happens in the SV_ExecUsercmd hook below (the engine's own cmd, before it is
    // copied into the client). Here: just run the stock bot path for this slot.
    __asm { mov edi, client }
    ((SvBotUsercmdFn)g_stub)(client);
}

// --- SV_ExecUsercmd (0x4E7760) hook: the one place the engine's cmd can be steered ---------------
// SV_BotUsercmd builds a zero usercmd on the stack and calls SV_ExecUsercmd(client, &cmd), which
// copies it into client+0x20E94 (rep movsd, 44 bytes) and only THEN runs the think. Writing into
// gclient+0x333C was always overwritten by that copy (rizin: 0x476460 -> 0x4E9030 refreshes
// pers.cmd from client+0x20E94 every frame). So patch the stack cmd here, in place.
typedef void (__cdecl *SvExecUsercmdFn)(void* client, void* cmd);
static BYTE g_execStub[24];
// Offset of `buttons` inside the stack usercmd SV_BotUsercmd hands to SV_ExecUsercmd. 0x04 is what
// the binary says (see the mask table at the top of this file). Compile with -DBOTCMD_BUTTONS_08 to
// A/B against the old offset; with the stock generator off (BotCmd_StockGeneratorOff) the hook is
// the only button source, so "bots fire on GSC +attack" is the decisive live test for this value.
#ifdef BOTCMD_BUTTONS_08
#define UC_BUTTONS 0x08
#else
#define UC_BUTTONS 0x04
#endif
static void __cdecl SvExecUsercmdHook(void* client, void* cmd)
{
    int num = (int)(((BYTE*)client - (BYTE*)SVS_CLIENTS) / CLIENT_STRIDE);
    if (num >= 0 && num < MAX_BOTS && g_isBot[num] && g_cmd[num].active)
    {
        BotCmd* c = &g_cmd[num];
        BYTE* u = (BYTE*)cmd;
        int buttons = c->buttons;
        // Write ONLY the fields the scripts need, never memset the cmd: cmd+0x14 carries the weapon
        // the stock code copied from ps.weapon (0x4EC643); zeroing it (f317653 did) made the
        // engine commit weapon 0 (0x4274F5 -> 0x42756C) - the real cause of "gun gone 1.25 s after spawn" (bug #9).
        // Sprint is NOT auto-applied with W: the engine sprints only on cmd->buttons & 0x2 (0x41B38C),
        // which only the script's "+sprint" sets. The old "0x8000 while a human holds W" note was
        // 0x8000 = the tactical-grenade button (0x42BA80), nothing to do with movement.
        *(int*)(u + UC_BUTTONS) |= buttons;
        // VIEW ANGLES (hang7 "bots never look at me"): the stock generator fills the ucmd angles
        // with RANDOM values and the dispatcher stored pitch/yaw but nothing ever wrote them ->
        // bots could never turn (only knife kills landed). MW3 ucmd angles = 3 u8 at +0x08
        // ([0]=yaw, [1]=pitch, [2]=roll), byte = angle*256/360. PMove applies them to ps.view_angles,
        // weapon fire direction follows.
        if (c->anglesActive)
        {
            int yaw = c->yaw % 360; if (yaw < 0) yaw += 360;
            int pitch = c->pitch; if (pitch > 89) pitch = 89; if (pitch < -89) pitch = -89;
            u[0x08] = (BYTE)(int)((float)yaw * 256.0f / 360.0f) & 0xFF;
            u[0x09] = (BYTE)(int)(((float)pitch + 360.0f) * 256.0f / 360.0f) & 0xFF;
            u[0x0A] = 0;
        }
        // MELEE TARGET. IW5 reads the knife's victim from cmd+0x20 (11-bit entnum, only when
        // buttons & 4 = BTN_MELEE: 0x4D0486; the client fills it from ps+0x4E4), and the stock
        // SV_BotUsercmd memsets it to 0 (0x4EC60A). A +melee with target 0 is a shove, not a stab:
        // live, 205 zombie knife swings and not one kill - the victim was pushed back and the zombie
        // shot. c->meleeTarget is set by setarchive("botmeleeparams", slot, entnum, dist) a frame
        // before "+melee"; it is written only while the melee bit is down, so a stale value can
        // never leak into a normal frame.
        if ((buttons & BTN_MELEE) && c->meleeTarget > 0)
            *(unsigned short*)(u + 0x20) = (unsigned short)(c->meleeTarget & 0x7FF);
        // pulse verbs (jump / crouch toggle) live for exactly this one pass
        if (c->pulse) { c->buttons &= ~c->pulse; c->pulse = 0; }
        int fwd = (c->forward > 40) ? 127 : (c->forward < -40 ? -127 : 0);
        int rgt = (c->right > 40) ? 127 : (c->right < -40 ? -127 : 0);
        *(char*)(u + 0x1C) = (char)fwd;
        *(char*)(u + 0x1D) = (char)rgt;
        // weapon select (see WEAPON SELECT above): cmd+0x14 = the wanted index instead of the stock copy of ps.weapon.
        // Held every frame until the engine has committed it (ps.weapon == index): PM_CheckWeaponSwitch (0x427FF0) drops requests
        // that arrive in reload/melee states, and the stock seeding would overwrite cmd+0x14 again next frame.
        if (c->weaponPending)
        {
            BYTE* gc = BotClient(num);
            int cur = gc ? *(int*)(gc + PS_WEAPON) : -1;   // ps.weapon (-1 = gclient not readable, only the frame cap applies)
            int idx = c->weaponIdx;
            if (idx == 0) idx = c->weaponIdx = ResolveWeaponIndex(c->weapon);   // once; <0 = unknown weapon name
            if (idx <= 0)
            {
                Log("botcmd: weapon select slot %d -> %s refused: weapon name not found (0x4AC730)", num, c->weapon);
                c->weaponPending = 0;
            }
            else if (c->weaponFrames > 0 && cur == idx)
            {
                c->weaponPending = 0;   // committed: ps.weapon is the requested weapon now, the stock seeding takes over
            }
            else if (++c->weaponFrames > WEAPON_SELECT_FRAMES)
            {
                Log("botcmd: weapon select slot %d -> %s (idx %d) gave up after %d frames (ps.weapon %d)", num, c->weapon, idx, c->weaponFrames - 1, cur);
                c->weaponPending = 0;
            }
            else
            {
                *(int*)(u + UC_WEAPON) = idx;
                if (c->weaponFrames == 1)
                {
                    // the inventory state is logged, not enforced: it tells whether the GSC switchtoweapon miss (0x47D466) is what
                    // blocked this bot, while the switch still happens exactly as it would for a client
                    Log("botcmd: weapon select slot %d -> %s (idx %d)%s", num, c->weapon, idx,
                        BotOwnsWeapon(gc, idx) ? "" : " [NOT in the ps+0x274 inventory: GSC switchtoweapon longjmps here (0x47D466)]");
                }
            }
        }
    }
    ((SvExecUsercmdFn)g_execStub)(client, cmd);
}

static void InstallExecUsercmdHook(void)
{
    BYTE* fn = (BYTE*)SV_EXEC_USERCMD;
    static const BYTE EXPECT[] = { 0x53, 0x8B, 0x5C, 0x24, 0x0C };
    if (memcmp(fn, EXPECT, sizeof(EXPECT)) != 0) { Log("botcmd: SV_ExecUsercmd prologue mismatch - hook NOT installed"); return; }
    static const int PROLOGUE = 5;   // 53 | 8B 5C 24 0C  (push ebx; mov ebx,[esp+0xC]) = exactly 5 bytes
    memcpy(g_execStub, fn, PROLOGUE);
    g_execStub[PROLOGUE] = 0xE9;
    *(LONG*)(g_execStub + PROLOGUE + 1) = (LONG)((LONG_PTR)(fn + PROLOGUE) - (LONG_PTR)(g_execStub + PROLOGUE + 5));
    DWORD op; VirtualProtect(g_execStub, sizeof(g_execStub), PAGE_EXECUTE_READWRITE, &op);
    VirtualProtect(fn, 5, PAGE_EXECUTE_READWRITE, &op);
    fn[0] = 0xE9;
    *(LONG*)(fn + 1) = (LONG)((LONG_PTR)(void*)SvExecUsercmdHook - (LONG_PTR)(fn + 5));
    VirtualProtect(fn, 5, op, &op);
    Log("botcmd: SV_ExecUsercmd hook installed");
}

static void InstallBotUsercmdHook(void)
{
    BYTE* fn = (BYTE*)SV_BOT_USERCMD;
    static const BYTE EXPECT[] = { 0x83, 0xEC, 0x2C, 0x83, 0xBF, 0x24, 0x14, 0x02, 0x00, 0x00 };
    if (memcmp(fn, EXPECT, sizeof(EXPECT)) != 0) { Log("botcmd: SV_BotUsercmd prologue mismatch - hook NOT installed"); return; }
    static const int PROLOGUE = 10;   // 83 EC 2C | 83 BF 24 14 02 00 00
    memcpy(g_stub, fn, PROLOGUE);
    g_stub[PROLOGUE] = 0xE9;
    *(LONG*)(g_stub + PROLOGUE + 1) = (LONG)((LONG_PTR)(fn + PROLOGUE) - (LONG_PTR)(g_stub + PROLOGUE + 5));
    DWORD op; VirtualProtect(g_stub, sizeof(g_stub), PAGE_EXECUTE_READWRITE, &op);
    VirtualProtect(fn, PROLOGUE, PAGE_EXECUTE_READWRITE, &op);
    fn[0] = 0xE9;
    *(LONG*)(fn + 1) = (LONG)((LONG_PTR)(void*)SvBotUsercmdGate - (LONG_PTR)(fn + 5));
    memset(fn + 5, 0x90, PROLOGUE - 5);
    VirtualProtect(fn, PROLOGUE, op, &op);
    Log("botcmd: SV_BotUsercmd hook installed");
}

// --- Task 9: switch off the stock testClients_* random generator -------------------------------
// SV_BotUsercmd (0x4EC5F0) builds EVERY test client's cmd from randomness before SV_ExecUsercmd:
//   0x4EC680 dvar* [0x575D974] (testClients_doAttack, default 1)  -> 0x4EC68C or dword [esp+8], 0x01
//   0x4EC6A3 dvar* [0x575D984] (testClients_doReload, default 1)  -> 0x4EC6AF or dword [esp+8], 0x20
//   0x4EC6B4 dvar* [0x1F92E8C] (testClients_doCrouch, default 0)  -> 0x4EC6BF or dword [esp+8], 0x200
//   0x4EC6C7 dvar* [0x575D97C] (testClients_doMove, default 1)     -> random forwardmove/rightmove bytes
//   0x4EC745 dvar* [0x575D924] (testClients_watchKillcam, def 1)  -> 0x4EC763 or [esp+8], 0x20 when 0
// (name <-> global from the engine's own registrations at 0x4EAE70..0x4EAEEE, Dvar_RegisterBool
//  0x51DF70; the gate reads byte [dvar+0xC] = current.enabled). These bits fought the GSC input
// (reload spam with clip=29, crouch flicker, random wandering). Force them through the engine's own
// setter, Dvar_SetBool 0x51E470 (callee keeps its args: dvar at [esp+4], 16-byte dvar_value_t by value
// at [esp+8..0x18], enabled = byte [esp+8]; for a type-0/flags-0 dvar the core setter 0x51CD00
// writes current (+0xC) and latched (+0x1C) at 0x51D240). Re-asserted every pump pass because a config
// re-exec can bring them back.
#define DVAR_TESTCLIENTS_DOATTACK     (*(void**)0x0575D974)
#define DVAR_TESTCLIENTS_DORELOAD     (*(void**)0x0575D984)
#define DVAR_TESTCLIENTS_DOCROUCH     (*(void**)0x01F92E8C)
#define DVAR_TESTCLIENTS_DOMOVE       (*(void**)0x0575D97C)
#define DVAR_TESTCLIENTS_WATCHKILLCAM (*(void**)0x0575D924)
static void DvarSetBool(void* dvar, int v)
{
    __asm
    {
        push 0
        push 0
        push 0
        push v
        push dvar
        mov  eax, 0x51E470
        call eax
        add  esp, 0x14
    }
}
static void ForceTestClientDvar(void* dvar, int want, const char* name)
{
    if (!dvar) return;
    BYTE* d = (BYTE*)dvar;
    if (d[8] != 0) return;                       // not a bool dvar (type byte +8): leave it alone
    if (d[0xC] == (BYTE)want) return;
    int was = d[0xC];
    DvarSetBool(dvar, want);
    Log("botcmd: stock testClients_* generator: %s -> %d (was %d)", name, want, was);
}
void BotCmd_StockGeneratorOff(void)
{
    ForceTestClientDvar(DVAR_TESTCLIENTS_DOATTACK, 0, "testClients_doAttack");
    ForceTestClientDvar(DVAR_TESTCLIENTS_DORELOAD, 0, "testClients_doReload");
    ForceTestClientDvar(DVAR_TESTCLIENTS_DOCROUCH, 0, "testClients_doCrouch");
    ForceTestClientDvar(DVAR_TESTCLIENTS_DOMOVE, 0, "testClients_doMove");
    ForceTestClientDvar(DVAR_TESTCLIENTS_WATCHKILLCAM, 1, "testClients_watchKillcam");   // 1 = do NOT press reload
}

// forget a slot's script input (called by the pump when it reclaims a bot slot after a map reload)
void BotCmd_ClearSlot(int num) { if (num >= 0 && num < MAX_BOTS) { memset(&g_cmd[num], 0, sizeof(g_cmd[num])); } }

// --- install -----------------------------------------------------------------------------
// gsc-tool only knows stock IW5 builtin names, so Bot Warfare's "botaction" etc. cannot be
// compiled. The Tekno adapter routes every bot call through ONE stock METHOD builtin whose slot
// Tekno emptied (stub 0x47B700):   self setrank("botaction", "+attack")
// Here that slot gets a dispatcher that branches on the first (string) argument.
// CORRECTED with rizin (2026-12-22), three readings of the engine's own "return" helpers:
//   0x4DE2B0  Scr_AddUndefined(void): if (numParams) ClearOutParams(); if (top==limit) Sys_Error(...);
//             push {undefined, type 0}. NO argument.
//   0x4DE300  Scr_AddEntity(entNum): same prologue, then {entNum from [esp+4], type 1} and a tail-jump to
//             0x4D8D00 = AddRefGameEntity (inc word [entNum*8+0x1CFBB00]). ONE argument.
//   0x4DE360  Scr_AddString? -> 0x4DB450 (SL_GetString) then 0x4DE300 with the id: confirms 0x4DE300 takes
//             a value from the stack.
// The old macro called 0x4DE300 WITHOUT its argument: [esp+4] was the return address, so every
// printconsole/non-string call pushed a bogus type-1 "entity" (id = return address, refcount bumped at
// garbage memory) that nothing ever released -> the VM stack grew until "Internal script stack overflow"
// (3 crashes per session, 1647 non-string lines right before each). A first fix used 0x4DE2D0, which is
// NOT a pusher but the `call Sys_Error` INSIDE 0x4DE2B0's overflow branch -> overflow on the first call
// (smoke p1-wire). 0x4DE2B0 is the only correct address.
#define Scr_AddUndefined() ((void (__cdecl *)(void))0x4DE2B0)()
typedef void (__cdecl *ScrAddIntRawFn)(int);
#define Scr_AddInt(v) ((ScrAddIntRawFn)0x4DE1C0)(v)

// Every path out of this dispatcher MUST leave exactly one value on the VM stack: the compiler
// emits OP_DecTop after each builtin call, and GSC code reads the result. Returning nothing
// shifts the whole VM stack (next call's arguments land on the wrong slots -> "parameter is not
// a const string" longjmp inside the engine -> corrupted VM cursor -> crash 0xDECA6).
static void __cdecl GscBotDispatch(void)
{
    int np = Scr_GetNumParam();
    if (np < 1) { Scr_AddUndefined(); return; }
    // The stock game ALSO calls setrank (maps\mp\gametypes\_rank: "self setrank(x)", "ent setrank(a,b)")
    // with INT arguments, and our dispatcher sits in that slot. Reading such an argument as a string
    // raises a VM type error (Scr_GetString -> longjmp -> corrupted VM -> AV on the next opcode
    // fetch, crash at 0x4DECA6). Only take calls whose first argument really is a string; every
    // other call is the stock setrank, which Tekno stubbed to a bare 'ret' anyway.
    if (np < 1) { Scr_AddUndefined(); return; }
    {
// VM value types (Ghidra FUN_004dd7b0 / FUN_004dd9a0, confirmed by the live type guards):
// 1 = object/entity, 2 = string, 3 = int, 5 = float, 6 = int as returned by Scr_GetInt's own
// check (0x4DE1C0 Scr_AddInt stores 6 - NOT "const string", the old comment here was wrong).
// The SCR_GET_TYPE guards below are the authority; this comment just mirrors them.
        int t0 = SCR_GET_TYPE(0);
        if (np <= 0 || t0 != 2) { if (g_logCalls < 400) { g_logCalls++; Log("botcmd: non-string arg0 (type %d, np %d) -> stock stub", t0, np); } Scr_AddUndefined(); return; }
    }
    const char* op = Scr_GetString(0);
    // first method/function calls ever: logged unconditionally, so a dead slot is visible immediately
    // per-call tracing is OPT-IN (TEKNO_BOT_TRACE=1): every Log() is a synchronous WriteFile on
    // the game thread under g_lock, and at 10 bots x 20 Hz the dispatcher logging alone was
    // hundreds of disk writes a second - the in-game lag a player reported. Play gets errors and
    // lifecycle lines only.
    static int s_trace = -1; if (s_trace < 0) s_trace = GetEnvironmentVariableA("TEKNO_BOT_TRACE", NULL, 0) > 0;
    if (s_trace) { static LONG s_first = 0; LONG k = InterlockedIncrement(&s_first); if (k <= 3) Log("botcmd: DISPATCH#%ld op='%s' np=%d self=%d", k, op, np, SelfNum()); }
    // Input ops are the proof that botmovement/botangles reach the dll: log the first 40 of each
    // regardless of the generic 400-call budget (printconsole from the GSC scripts eats that).
    static LONG s_inLogs = 0;
    if (s_trace && g_logCalls < 60) { g_logCalls++; Log("botcmd: op='%s' np=%d", op, np); }   // 60, not 400: the budget was eaten by botmovement within a second
    else if (!_stricmp(op, "botmovement") || !_stricmp(op, "botangles") || !_stricmp(op, "botaction"))
    { if (s_trace && InterlockedIncrement(&s_inLogs) <= 40) Log("botcmd: INPUT op='%s' np=%d self=%d", op, np, SelfNum()); }
    if (!_stricmp(op, "printconsole") && np >= 2)
    {
        // the message must be a string; "text" + int in GSC yields a non-string value and
        // Scr_GetString would longjmp (kill the calling thread -> corrupted VM cursor -> crash)
        int t1 = SCR_GET_TYPE(1);
        if (t1 == 2) { if (g_logCalls < 4000) Log("gsc: %s", Scr_GetString(1)); }
        // capped: the stack leak this used to symptomise is fixed (Scr_AddUndefined below), a loop that
        // keeps building a non-string message must not fill the log
        else { static LONG s_nonStr = 0; if (InterlockedIncrement(&s_nonStr) <= 5) Log("gsc: <non-string msg type %d>", t1); }
        Scr_AddUndefined(); return;
    }
    if (!_stricmp(op, "fileexists") && np >= 2) { Scr_AddInt(0); return; }
    if (!_stricmp(op, "fileread")) { Scr_AddUndefined(); return; }
    // setarchive( "botreclaim" ): bots_init() on a NEW map asks the pump to drop every bot slot so the
    // connect flow re-creates them (after a map change the engine leaves NA_BOT slots at state 5 with
    // sess.sessionState 2, which looks "re-entered" to the reclaim sweep - the script knows better).
    if (!_stricmp(op, "botreclaim")) { extern volatile LONG g_reclaimEpoch; InterlockedIncrement(&g_reclaimEpoch); Log("botcmd: botreclaim -> %ld", g_reclaimEpoch); Scr_AddUndefined(); return; }

    // --- input via the FUNCTION slot (proven reachable: printconsole comes through here) ----------
    // The engine never reaches our dispatcher for METHOD calls (self setrank(...) is compiled to
    // CallBuiltinMethod3/4, id 0x826C, but the VM resolves the handler elsewhere). So the GSC passes
    // the client slot explicitly through the function slot instead:
    //   setarchive( "botmovement", slot, forward, right )   setarchive( "botangles", slot, pitch, yaw, roll )
    //   setarchive( "botaction",   slot, "+attack" )         setarchive( "botstop",   slot )
    //   setarchive( "botweapon",   slot, "killstreak_uav_mp" )   -> cmd+0x14 = weapon index, held until the engine switched (WEAPON SELECT)
    if ( (!_stricmp(op, "botmovement") || !_stricmp(op, "botangles") || !_stricmp(op, "botaction") || !_stricmp(op, "botstop") || !_stricmp(op, "botweapon") || !_stricmp(op, "botmeleeparams") ) && np >= 2 && SCR_GET_TYPE(1) == 6 )   /* 6 = int (the slot number) */
    {
        int sn = Scr_GetInt(1);
        if (sn >= 0 && sn < MAX_BOTS)
        {
            BotCmd* c = &g_cmd[sn]; c->active = 1;
            if (!_stricmp(op, "botmovement") && np >= 4) { c->forward = Scr_GetInt(2); c->right = Scr_GetInt(3); }
            else if (!_stricmp(op, "botangles") && np >= 5) { c->pitch = (int)Scr_Num(2); c->yaw = (int)Scr_Num(3); c->roll = (int)Scr_Num(4); c->anglesActive = 1; }
            else if (!_stricmp(op, "botaction") && np >= 3) { const char* a = Scr_Str(2); if (a) ApplyAction(c, a); }
            else if (!_stricmp(op, "botweapon")) RequestWeapon(c, sn, (np >= 3 && SCR_GET_TYPE(2) == 2) ? Scr_GetString(2) : NULL);   /* 2 = string */
            else if (!_stricmp(op, "botmeleeparams") && np >= 3) { c->meleeTarget = Scr_GetInt(2); c->meleeDist = Scr_GetInt(3); }
            else if (!_stricmp(op, "botstop"))
            {
                c->active = 0; c->buttons = 0; c->pulse = 0; c->forward = 0; c->right = 0; c->weaponPending = 0; c->meleeTarget = 0; c->meleeDist = 0;
                // the mover keeps consuming the STORED cmd (pers.oldcmd) after we stop steering:
                // clear the movement buttons we put there or the bot walks on forever
                BYTE* ge = (BYTE*)0x018FBB28 + (size_t)sn * 0x274; BYTE* gc = *(BYTE**)(ge + 0x158);
                if (gc) { }   // (buttons live in the cmd we rebuild every frame; botstop flips active=0)
            }
            { static LONG s_fn = 0; if (s_trace && InterlockedIncrement(&s_fn) <= 12) Log("botcmd: INPUT(fn) op='%s' slot=%d fwd=%d yaw=%d", op, sn, c->forward, c->yaw); }
        }
        Scr_AddUndefined(); return;
    }

    int n = SelfNum();
    if (n >= 0 && n < MAX_BOTS)
    {
    BotCmd* c = &g_cmd[n];

    // METHOD-BRANCH STACK CONTRACT: every path out of here must leave EXACTLY ONE value on the VM
    // stack, same as the function branch above. Until 2026-12-22 this branch returned without
    // pushing anything: the compiler emits OP_DecTop after a method call, so each unpushed call
    // shifted the VM stack by one slot, and after ~10 bots' worth of setrank() calls the next
    // OP_CreateArray read a stale float as its element count -> "MT_AllocIndex: failed allocation
    // of -344 bytes" (-339 on war), server dead, on the 10th bot every time. Track whether a
    // path pushed a value; push undefined when none did.
    int pushed = 0;
    if (!_stricmp(op, "botaction") && np >= 2) { const char* a = Scr_Str(1); if (a) ApplyAction(c, a); c->active = 1; }
    else if (!_stricmp(op, "botstop")) { c->active = 0; c->anglesActive = 0; c->buttons = 0; c->pulse = 0; c->forward = 0; c->right = 0; c->weaponPending = 0; c->meleeTarget = 0; c->meleeDist = 0; }
    else if (!_stricmp(op, "botmovement") && np >= 3) { c->active = 1; c->forward = Scr_GetInt(1); c->right = Scr_GetInt(2); }
    else if (!_stricmp(op, "botangles") && np >= 4) { c->active = 1; c->pitch = (int)Scr_Num(1); c->yaw = (int)Scr_Num(2); c->roll = (int)Scr_Num(3); c->anglesActive = 1; }
    else if (!_stricmp(op, "botremoteangles") && np >= 3) { c->active = 1; c->remotePitch = Scr_GetInt(1); c->remoteYaw = Scr_GetInt(2); }
    else if (!_stricmp(op, "botmeleeparams") && np >= 3) { c->meleeTarget = Scr_GetInt(1); c->meleeDist = Scr_GetInt(2); }
    else if (!_stricmp(op, "botweapon")) RequestWeapon(c, n, (np >= 2 && SCR_GET_TYPE(1) == 2) ? Scr_GetString(1) : NULL);   /* 2 = string */
    else if (!_stricmp(op, "botisclientvisible")) { Scr_AddInt(1); pushed = 1; }
    else if (!_stricmp(op, "printconsole") && np >= 2) { const char* m = Scr_Str(1); if (m) Log("gsc: %s", m); }
    else if (!_stricmp(op, "fileexists") && np >= 2) { Scr_AddInt(0); pushed = 1; }
    else if (!_stricmp(op, "fileread")) { Scr_AddUndefined(); pushed = 1; }
    if (!pushed) Scr_AddUndefined();
    return;
    }
    // not a bot slot: still one value for the caller (see above)
    Scr_AddUndefined();
    // hardening R2: an unknown op must be VISIBLE (capped) - a silent fall-through hid a
    // mis-typed script call for a whole debugging session once
    { static LONG s_unk = 0; if (InterlockedIncrement(&s_unk) <= 10) Log("botcmd: op '%s' not handled (np %d) -> undefined", op, np); }
}

// Method-call builtins live in the SAME table (ids overlap the function range; the VM distinguishes
// by opcode 0x76 CallBuiltin vs 0x8C CallBuiltinMethod). "setrank" compiles to method id 364,
// which Tekno emptied -> our dispatcher.
static void InstallBuiltins(void)
{
    DWORD op;
    // Methods and functions share ONE table (GSC_METHOD_TABLE == GSC_BUILTIN_TABLE): a method call
    // with id N reads A[N] at 0x1BF84E4 + N*4, same as a plain call. (The earlier 0x1BD8BF8 + (0x8000|id)*4
    // formula was wrong by 0x710 bytes: the dispatcher landed outside the table and never ran.)
    DWORD* m = (DWORD*)(GSC_BUILTIN_TABLE + GSC_ID_SETRANK * 4)   /* A[364]: the REAL method slot (the old 0x1BD8BF8+0x826C*4 address was 0x710 bytes past it -> our dispatcher never ran) */;   // == A[364]
    DWORD* f = (DWORD*)(GSC_BUILTIN_TABLE + GSC_ID_SETARCHIVE * 4);
    VirtualProtect(m, 4, PAGE_EXECUTE_READWRITE, &op); *m = (DWORD)(void*)GscBotDispatch; VirtualProtect(m, 4, op, &op);
    VirtualProtect(f, 4, PAGE_EXECUTE_READWRITE, &op); *f = (DWORD)(void*)GscBotDispatch; VirtualProtect(f, 4, op, &op);
    Log("botcmd: dispatcher installed: method setrank (A[364]) + function setarchive (A[333])");
    InstallBotUsercmdHook();
    InstallExecUsercmdHook();
    InstallCheckTimeoutsHook();   // per-frame pump host: drives BotPump every SV_Frame
    { extern void InstallCalcPingsHook(void); InstallCalcPingsHook(); }   // bots visible in the server browser (addtestclient.c)
}

void InstallBotCmd(void)
{
    static LONG once = 0;
    if (InterlockedCompareExchange(&once, 1, 0) == 0) { memset(g_cmd, 0, sizeof(g_cmd)); InstallBuiltins(); }
}

// called every poll alongside InstallAddTestClientHook: the engine rebuilds the builtin table on
// every FastFile load, so keep re-asserting our slots (same trick as the addtestclient slot).
void BotCmd_Reassert(void)
{
    static LONG g_slotsLogged = 0;
    DWORD op;
    DWORD* targets[3] = { (DWORD*)(GSC_BUILTIN_TABLE + GSC_ID_ADDTESTCLIENT * 4), (DWORD*)(GSC_BUILTIN_TABLE + GSC_ID_SETRANK * 4)   /* A[364]: the REAL method slot (the old 0x1BD8BF8+0x826C*4 address was 0x710 bytes past it -> our dispatcher never ran) */, (DWORD*)(GSC_BUILTIN_TABLE + GSC_ID_SETARCHIVE * 4) };
    void* ours[3] = { (void*)GscAddTestClient, (void*)GscBotDispatch, (void*)GscBotDispatch };
    int wiped = 0;
    for (int k = 0; k < 3; k++) if (*targets[k] != (DWORD)ours[k]) { VirtualProtect(targets[k], 4, PAGE_EXECUTE_READWRITE, &op); Log("botcmd: re-asserted slot %d (was %08X)", k, *targets[k]); *targets[k] = (DWORD)ours[k]; VirtualProtect(targets[k], 4, op, &op); wiped = 1; }
    // a wiped table means the engine loaded a FastFile: that is the map-reload signal the pump uses.
    // ONLY on a real re-assert: this runs every poll frame, bumping it unconditionally made the pump see a
    // "reload" every pass and sweep every not-yet-playing bot slot 8 s later (p3-decisive: 0 shots).
    if (wiped) { extern volatile LONG g_mapEpoch; InterlockedIncrement(&g_mapEpoch); }
    BotCmd_StockGeneratorOff();
    if (g_slotsLogged++ < 3) Log("botcmd: slots now seTrank=%08X setarchive=%08X dispatch=%08X", *(DWORD*)(GSC_BUILTIN_TABLE + GSC_ID_SETRANK * 4)   /* A[364]: the REAL method slot (the old 0x1BD8BF8+0x826C*4 address was 0x710 bytes past it -> our dispatcher never ran) */, *(DWORD*)(GSC_BUILTIN_TABLE + GSC_ID_SETARCHIVE * 4), (DWORD)(void*)GscBotDispatch);
}

// --- SV_CheckTimeouts (0x4EC300) -------------------------------------------------------------------
// Ghidra: it skips clients whose netchan type is 2 (NA_LOOPBACK) and drops everything else whose
// lastPacketTime is older than sv_timeout (EXE_TIMEDOUT). Our bots use NA_BOT (0) because
// SV_BotFrame only feeds SV_BotUsercmd to type-0 clients, so they would be dropped after ~5 checks
// (seen live: slots falling back to state 1). Skip our bot slots entirely (CoD4x does the same in
// SV_CalcPings: "if (netchan.remoteAddress.type == NA_BOT) lastPacketTime = svs.time").
typedef void (__cdecl *CheckTimeoutsFn)(void);
static BYTE g_ctStub[32];
extern void BotPump(void);
static void __cdecl CheckTimeoutsHook(void)
{
    BotPump();   // deferred connect + EnterWorld for bot slots (game thread, outside any VM)
    // Bot-keeper duty (hardening R3, game thread - the old BotKeeperThread did this from its own
    // thread, racing the game thread with unlocked client_t writes):
    //   - refresh the timeout clocks (bots never send packets, SV_CheckTimeouts would kick them)
    //   - keep ackSeq == sendSeq (bots never ACK; reliable-cmd overflow kick at diff 0x81)
    //   - forget dropped/zombie slots (state 0/1) INCLUDING their script input - today a reused
    //     slot inherited a stale g_cmd (buttons held down forever)
    BYTE* clients = (BYTE*)SVS_CLIENTS; int maxc = *(int*)SVS_MAXCLIENTS; if (maxc > 64) maxc = 64;
    int now = *(int*)SVS_TIME;
    for (int i = 0; i < maxc; i++)
    {
        if (!g_isBot[i]) continue;
        BYTE* cl = clients + (size_t)i * CLIENT_STRIDE;
        int st = *(int*)cl;
        if (st == 0 || st == 1)
        {
            BotCmd_ClearSlot(i); InterlockedExchange(&g_botNeedsEnter[i], 0); InterlockedExchange(&g_isBot[i], 0); extern void BotReleaseName(int); BotReleaseName(i);
            continue;
        }
        *(int*)(cl + 0x21464) = now;
        *(int*)(cl + 0x21468) = now;
        *(int*)(cl + 0x2146C) = now;
        *(int*)(cl + 0x21470) = 0;
        *(int*)(cl + 0x20E74) = *(int*)(cl + 0x20E70);   // ackSeq = sendSeq (reliable overflow fix)
    }
    ((CheckTimeoutsFn)g_ctStub)();
}
static void InstallCheckTimeoutsHook(void)
{
    BYTE* fn = (BYTE*)0x4EC300;   // expected bytes verified against the live binary in BinaryGateVerify();
                                  // check them here too so a late patch attempt can never copy garbage
    static const BYTE EXPECT[] = { 0x83, 0xEC, 0x08, 0xA1, 0x60, 0xD9, 0x75, 0x05 };
    if (memcmp(fn, EXPECT, sizeof(EXPECT)) != 0) { Log("botcmd: SV_CheckTimeouts prologue mismatch - hook NOT installed"); return; }
    static const int PROLOGUE = 8;
    memcpy(g_ctStub, fn, PROLOGUE);
    g_ctStub[PROLOGUE] = 0xE9;
    *(LONG*)(g_ctStub + PROLOGUE + 1) = (LONG)((LONG_PTR)(fn + PROLOGUE) - (LONG_PTR)(g_ctStub + PROLOGUE + 5));
    DWORD op; VirtualProtect(g_ctStub, sizeof(g_ctStub), PAGE_EXECUTE_READWRITE, &op);
    VirtualProtect(fn, PROLOGUE, PAGE_EXECUTE_READWRITE, &op);
    fn[0] = 0xE9;
    *(LONG*)(fn + 1) = (LONG)((LONG_PTR)(void*)CheckTimeoutsHook - (LONG_PTR)(fn + 5));
    memset(fn + 5, 0x90, PROLOGUE - 5);
    VirtualProtect(fn, PROLOGUE, op, &op);
    Log("botcmd: SV_CheckTimeouts hook installed (bots never time out)");
}
