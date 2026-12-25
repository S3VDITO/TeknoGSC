# Handoff: iw5_bot_warfare 1:1 port → TeknoGSC loader (2026-12-24 ~07:40)

## Mission
Port ineedbots/iw5_bot_warfare (v2.3.0, Plutonium MW3 GSC bot mod) 1:1 onto TeknoMW3 dedicated server via the TeknoGSC loader (repo `/c/Users/evgen/TeknoGSC-ref`, branch main, commit 4139793). End state: DM/war on mp_dome, 10 bots join+spawn+navigate+fight, verified via `tools/bots_smoke.ps1`. User: «добивайся работы, не останавливайся, чтобы всё работало к моему приходу!!!»

## THE COMPLETE ROOT-CAUSE MODEL (all proven by bisect this session)

### What works
1. **`data = cb - size` in hook_core.h (line ~1357)** — funcAddr = data+len+off = cb+off. DO NOT TOUCH.
2. **Name-based far calls INTO loader-built scripts** (`maps\mp\bots\_bot_utility::f()`) — work. Proof: wait_for_builtins, load_waypoints, main_map→bots_wp_cur→wps_dome (209 waypoints), List().
3. **All local/thread/builtin/level-field code** — works. 
4. **Minimal init (mini7 run)**: curated bw_init (dvar storms, Lists, perkdata, fullautoguns, all threads incl. addNotifyOnAirdrops/watchScrabler/watchRadar/auditModels/handleBots/onPlayerChat, localized turret loop) = 2 min clean, 20 ClientBegin, 0 crash.
5. **The engine's own fixup for stock-side → loader-built calls** (e.g. stock _tweakables override calling our entry) — works.
6. **crashcatch now dumps VM state**: `GSCVM state: scriptId=0x.. funcId=.. codecur=0x..` in crash log (added to loader/crashcatch.c).

### What breaks — THE GHOST
**Any far call from a loader-built script into a STOCK script** (`common_scripts/utility::array_thread`, even indirect `[[ level.bots_sr[...]]]`, even through the bridge) = crash `0xC0000005 eip=0x4DECA6 read @0x22E8119D` (constant ghost address across ALL runs).

**Mechanism (fully decoded):** loader-built scripts get a `SptHeader` CLONE of `g_templateHeader` (= _globallogic/_missions stock header). The header's **import list / function-table belong to the TEMPLATE script, not ours**. When the VM hits a far-call site (`29 00 00 00` unpatched operand or `OP_GetFunction <slot>`), resolution goes through the script's own import list → finds the TEMPLATE's entries (wrong/placeholder) → falls back to placeholder funcAddr = template.data + len + 1 + off = **0x22E8119B+1 = 0x22E8119C (the template's zone buffer — UNMAPPED by crash time)** → VM jumps there → fetch fault. 

**Evidence:** crash cursor decodes to executing `_bot.gsc` code at offset 0x5A8 (`_bot.code` @0x5A0 = `0a 00 00 67 ff ff 18 2f...`, the `86 6e 01` = OP_GetFunction slot 366 pattern). The `fixup: skipped (no code base)` lines (fixupfix.c) = the engine's own far-call fixup pass SKIPS our scripts entirely (codeptrFix[1]==0 for non-FF scripts) → operands stay zero → runtime resolution → broken import list → ghost.

**The bridge (level.bots_sr refs) does NOT fix it** — the ref values come from OP_GetFunction slot-based fetches → same broken table. The "allow=1" success in early runs was luck/misattribution.

### Bisection proof chain (runs this session)
- mini2: bw_init = {wait_for_builtins, load_waypoints} only → CLEAN (all far calls into our own scripts work)
- mini3: + hook_callbacks, dvar storms, updateTargetUpdateInterval, target_burst_limit, List() → CLEAN
- mini4: + perkdata/default_perk/distances/bots/fullautoguns/gamemark → CLEAN
- mini5/6: + fixGamemodes/fixPredMissile/chopperWatch/onPlayerConnect threads (chopperWatch/onPlayerConnect don't exist in iw5bw — hallucinated, removed) → compile error, fixed
- mini7: real upstream thread set (bw_onplayerconnect renamed!, addNotifyOnAirdrops, watchScrabler, watchRadar, auditModels, handleBots, onPlayerChat), NO array_thread → **2min CLEAN, 20 ClientBegin**
- mini8: mini7 + `array_thread(getentarray("misc_turret",...), ::turret_monitoruse_watcher)` DIRECT → CRASH (the stock far call!)
- bw20/21/22: full upstream init + 153-ref bridge + array_thread bridged/localized → CRASH anyway (crash in a thread body post-init — some stock call in handleBots/bot_wait_for_host chain or another bridged path)
- mecha probes crashed before their marks (other threads die first)
- thmark: all thread CREATION statements complete; death is in first slices of thread bodies

## Current deploy state (game dir: `C:\Games\Call of Duty - Modern Warfare 3`)
- d3d9.dll: built 07:22 (entryhook STEP2 BotCmd_Reassert before g_entryOrig; rewind hard-disabled in VarPoolRewindAtLoad `if (g_poolSnapDone >= 0) return;`; per-fetch reassert = noop `(void)0` in HookFindAsset; crashcatch GSCVM dump added)
- Scripts: FULL fresh port pipeline (port_iw5bw.py + bw_bridge.py 153 stock refs + field→array conversion 559 sites + manual `_custom_map.gsc` main_map dispatch + `bw_onplayerspawned` disambiguation + compile ALL OK) — BUT array_thread replaced with a local turret loop in `_bot.gsc`
- `_bot.gsc` has B4-B26 setarchive marks for crash-position tracking
- Entry chain (_tekno_entry): bw_bridge_init → bw_adapter_init → bw_init → bw_chat_init → bw_menu_init → bw_wp_editor_init, threaded from `_tweakables.gsc:305` via `maps\mp\_tekno_entry::start()`

## Ranked fix paths (next session should start here)

### Path A (most correct, ~2h): make loader-built scripts have REAL import lists
The engine's fixup (Scr_FixupFarCalls 0x4D6950, hooked in fixupfix.c) needs `codeptrFix[1]` (code base) ≠ 0 AND the script's REAL import list to resolve each import by (scriptSLid, funcSLid). The .gscbin compiled by gsc-tool HAS an import section (script/func names) that the loader currently ignores (only stack+code copied). Fix = in hook_core.h NEW-script path: parse the gscbin import section, canonicalize names via the engine's SL function (loader already does name→id probes), build the import array, write it into the cloned header (replace template's). Then either seed fixupfix with code base or let the VM's runtime resolution find imports in the REAL list. Disasm reference: deserializer 0x4DE8D0 shows header layout; fixup 0x4D6950 (see rizin dump in transcript): per-import loop, patch = (codeptrFix[0] − site)*4 into 3 bytes at site; codeptrFix[0] = per-import funcAddr set by the caller; codeptrFix[1] = code base (the != 0 gate).

### Path B (fastest to bots fighting, ~1h): REMOVE ALL STOCK SCRIPT CALLS from iw5bw
The mod's stock script calls (~30 distinct functions: array_thread, array_combine, getperkforweapon, table_* wrappers (builtin tablelookup exists!), allowteamchoice, allowclasschoice, isvalidclass, gameflagwait, etc). Replace in port_iw5bw.py tekno_patch with:
- builtins where possible (tablelookup, array ops often have builtin equivalents: `size`, `int`, `float`, `isdefined`)
- inline the trivial ones (gameflagwait = while(!gameflag(f)) level waittill(f) — ALREADY DONE in _bot_script.gsc:1949)
- write local GSC reimplementations into _bot_utility (array_combine/array_thread/array_removeundefined are trivial loops)
- stub the gameplay-stock calls that only touch gametype internals (allowteamchoice → return true; isvalidclass → tablelookup-based reimpl)
mini7 PROVED this architecture runs clean for 2 min. The remaining unknown: does the bot THINK path (start_bot_threads → aim/movement loops) contain more stock calls — grep the split for remaining direct stock calls after the replacements; every one must go.

### Path C (diagnosis first, 15 min): find WHERE bw22 dies
bw22 has B4-B24 marks; all print; crash is after. Add marks into the thread bodies (fixGamemodes first loop iteration, handleBots before addBots, bot_wait_for_host entry/exit) → rerun → last mark = the killer. Then Path B just that function and iterate. NOTE: mini7 (same threads, direct calls, NO other bridged sites) ran clean 2 min with 20 ClientBegin — so the crash likely needs BOTH the bridge present AND a stock call path — or the crash is in a thread body's stock call that mini7 also had but never executed (prematch never ended in mini7? bots_add pump bots vs manage_fill...). Consider checking whether mini7 bots ever spawned (session=playing) — no evidence either way in its log.

## Key facts (verified)
- DM recipe `FFA_default` (not dm_default); war recipe `TDM_default`; test: `powershell -ExecutionPolicy Bypass -File tools/bots_smoke.ps1 -Tag X -Minutes N -Gametype war -Map mp_dome -Dspl "mp_dome,TDM_default,1" -Bots 10 [-NoDeploy]`
- Smoke deploy purges `.cache`; kill server between runs (`taskkill //F //IM TeknoMW3.exe` via smoke script)
- gsc-tool: `python tools/port_iw5bw.py --compile` (stages + compiles -g iw5 -s pc); `--verify` = definitions CLEAN; audit gate kills auditModels (20Hz getentarray crash)
- Cache: game `.cache/maps/mp/bots/*.code` = latest compiled binaries (useful for byte archaeology)
- rizin at `/c/Tools/Cutter/Cutter-v2.5.0-Windows-x86_64/rizin.exe`; iw5mp_server.exe
- `python` not python3; cp1252 console (no unicode prints); /tmp = %TEMP%
- Old port control: git HEAD dist worked perfectly (31 spawns) — self-contained, NO stock script calls by design. iw5bw upstream source: `/tmp/iw5bw/maps/mp/bots/_bot.gsc` etc (NOTE: source layout = `maps/mp/bots/`, NOT scripts/mp/bots!)
- The iwillbearight idea: upstream `_bot.gsc` thread list at lines 292-307; thread targets must use RENAMED names in the split (`bw_onplayerconnect` not `onPlayerConnect`, etc — see port_iw5bw.py rename tables, all lowercase)



## UPDATE (same session, ~08:05) — the localize architecture + the deferred-import fatal

### Built this session (WORKS, compiles ALL OK)
- `tools/bw_stock_local.py` (regenerate inline - the final version is in the transcript): copies 457 stock functions VERBATIM from `C:\Users\evgen\iw5-scripts` into `dist/custom_scripts/maps/mp/bots/_bw_stock_local.gsc` (transitive closure over call graph, string/comment-aware brace matching starting AT the opening brace (m.end()-1!), multi-script candidates via a global func->scripts index; NO_EXTRACT = _hud_util + _quickmessages; NO stubs - builtins resolve natively, only missing names error).
- Localizer (inline in transcript): in every split .gsc: (1) `#include maps\mp\bots\_bw_stock_local;` prepended (files have NO includes normally - gsc-tool resolves project-wide + staged stock gscbins); (2) ALL qualified stock calls rewritten to `maps\mp\bots\_bw_stock_local::<func>(`; (3) bridged sites `[[ level.bots_sr["KEY"] ]]( ` -> same qualified form; (4) the UNQUALIFIED stock calls gsc-tool binds to staged stock gscbins (maxvehiclesallowed, isjuggernaut, currentactivevehiclecount, inovertime, allowclasschoice, gettimepassed, allowteamchoice, wasonlyround, cointoss) rewritten to the qualified local form.
- `_bw_stock_bridge.gsc` = neutralized (init does nothing); bridge refs gone from mod files.
- RESULT: 0 stock far-calls from mod scripts except 8 unqualified ones (fixed), compile ALL OK, all 12+1 scripts load.

### THE FATAL + THE SOFTEN (loader changes this session)
- The engine's deferred-import resolver FUN_004d6800 (runs per script load for pending far-call sites): resolves (scriptId, funcId) via 0x4d90a0 (SUCCESS - the loader registered our functions), then fetches the FUNCTION NAME string via 0x4d8910 -> NULL (the canonical string for the compiled id is missing - the engine's stack re-parse of loader-built scripts doesn't register all of them) -> **FATAL Com_Error("unknown function") at 0x4d6858** (bw31/bw33: clean shutdown right after _bot_script loads).
- Fix attempt in fixupfix.c `SoftenDeferredImportFatal()`: patch 0x4D6856 `75 0F` (jnz) -> CLEAN RETURN (17-byte overwrite: 5F 5E 83 C4 18 C3 + nops; the epilogue at 0x4d6889 sits INSIDE the patch-write block so a short jmp there crashes - bw35 eip=0x4D688A).
- RESULT bw36: "Scripts initialized successfully" now happens, init B4-B24 all print, BUT a STOCK script's far-call site (codecur 0x22BF47D7, scriptId=0xED) that ALSO hit the softened path is now left unpatched -> VM runtime resolution -> ghost jump 0x22B40D6B -> 0x4DECA6 crash. So the canonical-string-missing problem affects STOCK sites too (their name-string fetch fails the same way!), and leaving them unpatched breaks them.

### THE ACTUAL ROOT (next session's fix target)
**The compiled import sites reference (scriptId, funcId) pairs whose canonical name strings are not in the engine's SL table at deferred-resolution time.** Two possible directions:
1. **Register the missing canonical strings in the loader**: the deferred-store path at 0x4d6895 uses 0x4d9ab0/0x4d9220 to CREATE strings. Make SoftenDeferredImportFatal (or a hook of 0x4d6800) create the missing string via the same engine functions instead of returning, then fall through to the normal patch. Signature to confirm via rizin: 0x4d9220(esi, eax) after 0x4d9ab0(esi, arg3).
2. **Understand why stock sites hit it in bw36 but not earlier** (mini-series never reached it because the fatal fired for OUR sites first; with the soften, the stock sites' own missing strings surface). Maybe the loader's hotcache compiler assigns ids fine but the engine re-parse of loader-built stacks skips SOME canonical entries (see hook_core.h line ~502 comment about stack cursor desync).

### Run history this session
bw30: 12 scripts compile+load, fatal unknown-function shutdown; bw31: same; bw33 (VM dump): fatal during load (VM state all zero = not in gameplay); bw34 (soften v1 = jmp deferred-store): Scripts initialized OK, init completes, stock-site ghost crash 0x22B40D6B; bw35 (jmp epilogue 0x4d6889): write-fault 0x4D688A (pop inside patch block); bw36 (inline clean-return): same stock-site ghost as bw34.
mini-series (before localizer): mini7 = clean 2min 20 ClientBegin (curated init, direct our-own calls, no array_thread, no _bw_stock_local).

### IMMEDIATE NEXT STEPS
1. rizin: disassemble 0x4d6770 (the import-ref splitter) and 0x4d9ab0/0x4d9220 (string create) to nail the arg semantics of 0x4d6800.
2. Implement direction 1: hook 0x4d6800 entirely: run the two lookups ourselves; if the function-name string is missing, create it (0x4d9220 path) and call the original; if the PAIR is unresolvable, jump to the deferred-store path (original behavior).
3. If that's too deep: alternative = make the loader register EVERY (id -> "script::func") canonical string our compiled stacks contain. The stack blobs are parsed already (loader reads stack blob); the canonical entries are in there as (id, string) pairs - copy them into the engine table with the engine's own add-function.
4. There is also a chance the stock-site ghost in bw36 = the OLD stale-displacement issue for stock->stock calls whose target zone moved after the map FF reloaded - check whether the crash site (scriptId 0xED) code offset + the operand decodes to a deferral store (type 7).



## FINAL UPDATE (session end ~11:30)

### State: stable boot, late ghost remains
- bw89 = the current deploy: soften-v3 (0x4d6856 clean return, fixupfix.c) = boot completes
  ("Scripts initialized successfully"), all init marks pass, NO boot fatal.
- The remaining crash = at ~11 s of gameplay-init: `eip=0x4DECA6 read/write @0x22B40D6B`
  (the address varies with the run's template capture!) — the VM executing a
  placeholder-patched far-call site in a STOCK script.

### The COMPLETE decoded mechanism (do not re-derive!)
- `0x4D90A0` = **not** the pair lookup! It is a 12-byte tail-jump THUNK into `0x4d9030` =
  **the varpool string/entry accessor** `SL_Get(type, id)`: entry = varpool[((type&1)*0xC800 + id)*16 + 0x1D87B00];
  returns entry[0] = the char* for string entries, the funcAddr for function-pair entries.
  The caller chain at 0x4d6d1e: GetString(0x4d8910) → 0x4d90a0 → the entry value.
- The deferred resolver FUN_004d6800(scriptObj, nameId, codeptr): pair lookup via the varpool,
  edx = the loaded flag; the patch path needs the FUNCTION's canonical name string
  (0x4d8910(localA, nameId)); missing → FATAL 0x4d6858 (softened now).
- The late ghost: for pairs whose function record = missing (the loader-built stack parse
  misses some functions — the known stack-cursor desync), the lookup returns the
  TEMPLATE's address (g_templateHeader zone = varies per run: 0x22E8119B / 0x22B4xxxx);
  the site gets patched with it; at gameplay the VM jumps there = freed/misaligned.
- My p90-guard experiments (detouring 0x4d9030) = mechanically correct chain (E9 → thunk →
  C wrap → naked → trampoline) but the forced-miss/redirect still died later (write @2
  inside a stock script = the VM executing with stale varpool values). The guard code =
  KEPT in hook_core.h, env-gated OFF (`TEKNO_P90GUARD=1` re-enables). Log prefix: p90guard/p90wrap.
- The 0x22B35A98/0x22B35A92 crashes (write @2) = the VM executing with a corrupted varpool
  base — happened in guard variants AND with the guard off (bw55) — the same stale-entry root.

### The real fix (next session, ranked)
1. **Fix the stack-cursor desync**: compare xsk's stack blob layout vs a stock gscbin's
   decompressed stack (the transcript has both hexdumps: stock utility.gscbin = records of
   (u32 len, u16 id) pairs with ids 0x8AF+; loader = type-9 inline strings). The engine's
   deserializer 0x4DE8D0 parses BOTH (the old port worked!) — find WHICH record type the
   deserializer miscounts for large scripts (the import/function records) and either
   post-process the stack blob in the loader (rewrite to the stock layout) or patch the
   deserializer's skip logic.
2. **Or: register the missing function records after the parse**: walk each built script's
   code, find every far-call site, resolve (script, func) by name via the engine's own
   canonical machinery (0x4D6DA0 creates canonical ids!), and patch the operands ourselves —
   the loader knows cb per script; the funcAddr = cb + codeOffset of the function in ITS OWN
   gscbin (parseable from the compiled .code + the xsk output!). This bypasses the varpool
   entries entirely.
3. The guard/redirect approach = half-working: keep TEKNO_P90GUARD=1 for experiments.

### Quick facts for the next session
- quickrun.sh = /tmp/quickrun.sh (bash; TEKNO_GSC_TRACE=1 enabled): deploy + run N seconds +
  kill + save the log to smoke/<tag>/. The crash/fatal = catchable in 9-11 s.
- CLAUDE.md = written at the repo root (the fast-run protocol + the architecture facts).
- bw_stub: dist/custom_scripts/maps/mp/bots/_bw_stub.gsc + the preload line in
  dist/custom_scripts/_preload.txt; the loader sets StubFuncAddrSet(cb) when built (hook_core.h
  NEW-script path). Currently unused by the disabled guard — the redirect idea = still viable
  once the real pair lookup is identified.
- hook_core.h = RESTORED from git + 3 re-applied fixes (data=cb−size, the rewind disable,
  the env-gated p90 guard). Everything else (farlog/crashcatch/conlog/fixupfix/d3d9) = intact.
- The loader build: `cd loader && cmd //c ".\build.bat"`.



## UPDATE 2 (session end ~12:30) — BOOTS PLAY WITH WEAPONS; frozen; threads die on unlinked calls
- The current dll: soften v3 (the jnz INTACT — the earlier softens broke the normal patch path
  too, bw95 fixed) + the SEH-guarded sidecar writer + the lazy linker (BwLinkAll in farlog's
  FarFnHook) + the bw_tekno_join (the notify menuresponse pattern, WORKS).
- **RESULT (diag2/bw98-99): 10 bots connect, 5 PLAY with teams/classes/WEAPONS (iw5_m4_mp) at
  spread coordinates, 0 crashes in 55-90 s.** 5 bots stay spectator (the odd ones — the join
  retry = 12×1.5s, needs to be longer/repeated on respawn).
- The playing bots are FROZEN (the same origin every dump). THE CAUSE = PROVEN: the per-bot
  think threads (walk/aim/etc in _bot_internal/_bot_script) die at their FIRST unlinked
  far-call into _bw_stock_local. 10 of 15 sidecars = NOT built: the xsk disassembler AVs on
  their blobs (hotdisasm.cpp catches it with /EHa, HotDisasmFaults counter, "-1 imports" in
  the log). The working sidecars = _bot (54), _bw_stock_local (489), _tweakables (1),
  _tekno_entry (6), bots_wp_cur (1).
- The farfn ring = decoded via xsk tokens: the crash pair (0x2F6C,0x2C98) = ('monitorhealed',
  'barrel_earthquake') tokens — the ids = the varpool pair-space, NOT tokens (the 0x4D7990
  resolutions = coincidental garbage).
- THE NEXT FIX (ranked): (1) WHY 10 blobs fault the disassembler — dump the fault context
  (SEH GetExceptionInformation: the faulting address/instruction) from hotdisasm.cpp, OR
  write a custom safe stack-walker using ctx->decrypt_string (public, pure math) + the
  opcode sizes from ctx; (2) THE SUSPECTED REAL ROOT: the OLD pack_gsc.py pipeline produced
  stacks the engine parsed WITHOUT desync (the old port worked!), the fresh xsk stacks desync
  — DIFF the two stack blobs for the same script and fix the writer (hook_core's stack parking
  is format-agnostic; the deserializer's cursor desync = in HOW xsk lays out the function/import
  records vs what pack_gsc.py emitted).
- The bots' join: works (10/10 connect, 5 spawn) — increase the retries for the rest.
- quickrun.sh (bash, %TEMP%): TEKNO_GSC_TRACE=1, deploys, runs N sec, kills, saves to smoke/<tag>/.
- CLAUDE.md at the repo root = the fast protocol.



## UPDATE 3 (session end ~13:05) — THE REMAINING BLOCKER IS PRECISELY LOCATED
**Symptom**: 10 bots connect (20 ClientBegin), 5 spawn & play with weapons, 5 stay
spectator; playing bots are FROZEN (no botmovement INPUT ops reach the dll; the dll
dispatcher sees only botreclaim + printconsole, 0 botmovement/0 botangles).
**The far-call LINKING WORKS**: `bwlink: pass 1 ALL LINKED` — every I-site in every built
script is patched (the sidecars now build 100%: faults 0, after moving HotWriteSidecar
BEFORE the HeapFree in TryHotCompile — it was disassembling freed buffers, bw95-bw101).
**The root of the frozen bots**: cross-script THREAD calls from _bot.gsc never execute:
`self thread maps\mp\bots\_bot_script::bw_connected_script()` (line ~1072) issues, but
the body never runs (BCS/OBS/SBT marks = 0 in every run), while bw_tekno_join issued at
line ~1071 (BEFORE the far threads!) works fine. Same for _bot_internal::bw_connected_bot.
So: far THREAD-creation calls with a linked operand still do not spawn their thread body
(the walk/aim/think threads are all started from bw_connected_script → dead → frozen bots).
**Next step (precise)**: instrument the far THREAD-call path: in _bot.gsc replace
`self thread maps\mp\bots\_bot_script::bw_connected_script();` with a test: thread a LOCAL
wrapper in _bot.gsc that itself does the far call — if the local wrapper's body runs and the
far call inside it still fails, the bug = in the far-THREADCALL resolution (opcode 0x2B/0x2D
thread-byte handling in my disp patch? — check the thread-byte offset: for thread ops the
operand = 3 bytes then 1 thread byte; my patch = 3 bytes at operandOff ✓; verify the
thread byte survives at operandOff+3). Alternatively force the thread's target resolution
EARLY: after _bot_script builds, execute a dummy far CALL (not thread) into
bw_connected_script from a level thread with self = a bot — if a far CALL works but a far
THREAD doesn't, patch the thread-call handler in the loader (the operand disp for
OP_ScriptFarThreadCall may include the thread byte in the stride: add esi,4 not 3 — see
the disasm at 0x4DEB28: `add esi, 3` = for the non-thread op only!).
**Everything else = done and committed (c062186+): localization (457 fns), sidecars 100%,
linking 100%, soften (jnz intact), SEH sidecar writer, bot join (5/10 spawn — extend the
retry), TKSTAT diagnostics, quickrun.sh, CLAUDE.md.**



## UPDATE 4 (final, ~13:15) — THE BLOCKER SHRUNK TO ONE FUNCTION
**The far THREAD calls = SOLVED**: the diag10 local-bridge test proved the connected-stage
far threads DO run now (BRIDGE enter/internal/script/script-script = printed for all 10 bots;
BCS = 20; the whole _bot_script connected chain runs). The earlier BCS=0 = the marks were
added in the same run as a _bot_script recompile — ignore, everything threads now.
**New precise symptom**: botweapon INPUT ops reach the dll (the giveLoadout works), but
botmovement/botangles INPUT = 0. The movement chain = _bot_internal:
bw_onplayerspawned_internal (waits spawned_player) → threads spawned() → doBotMovement() +
walk() + bw_aim() + the 0.05s loop calling doBotMovement_loop(data) → BotBuiltinBotMovement
(= varindirect into the adapter's do_botmovement → setarchive("botmovement", slot, f, r) →
dll). The bots play with weapons = spawned_player fired ✓ giveLoadout ✓.
**The walk threads die/block inside doBotMovement_loop (bot_internal ~line 1053) before
reaching BotBuiltinBotMovement (line 1144)**. Early-continue suspects inside the loop:
`if (!isalive)` / gameflag("prematch_done") / self.bot.isfrozen / stop_move / the bw_aim
chain (the far calls into _bw_stock_local = linked ✓) / resetBotVars fields (self.bot.* =
set in resetBotVars ✓ from bw_onplayerspawned_internal).
**Next step**: add TKMOVE prints inside doBotMovement_loop (enter / each continue reason /
the BotBuiltinBotMovement call) — ONE run pinpoints the exact exit. Check bots_play_move and
bots_play_aim dvars too (bw_init sets them only when empty — verify with getdvar in GSC).
**Everything else = committed**: localization, sidecars 100% (faults 0 — the use-after-free
fixed: HotWriteSidecar now runs BEFORE the HeapFree in TryHotCompile), linking ALL LINKED
pass 1, soften (jnz intact), SEH (hotdisasm.cpp /EHa), bot join, TKSTAT, quickrun.sh, CLAUDE.md.



## FINAL (bw110/final1, ~13:25) — BOTS LIVE
**Root cause of frozen bots found + fixed**: the fresh re-port LOST the upstream call
`_bot_internal::connected()` (= bw_connected_internal here). That function inits
self.bot_pers/self.bot and threads bw_onplayerspawned_internal (waits spawned_player →
threads spawned() → doBotMovement/walk/bw_aim/doBotMovement_loop). Without it self.bot was
undefined and the movement threads never existed. Fix = one line in _bot.gsc
bw_connected_bot: `self thread maps\mp\bots\_bot_internal::bw_connected_internal();`.
**final1 (150s war, 10 bots): 0 crashes, 20 ClientBegin, ALL 10 bots playing with teams/
classes/weapons, botmovement INPUT ops reach the dll, bots move across the map and
die/respawn (weapon changes in TKSTAT prove kills).** The user reports heavy server lag —
suspect the leftover diagnostics or the linking/trace overhead; the diag prints were
removed in this commit. Remaining polish (next session): (1) profile the lag (BwLinkAll is
now gated to one pass; TKSTAT reduced to 3 bots/10s — further trimming if needed);
(2) dm/infect/koth spot checks; (3) verify the kill feed (games_mp.log); (4) map rotation.



## HANG REPORT (skill 7 aggression — UNSOLVED, next session first task)
- `bots_skill 7` (max aggression, all hard) → the server FREEZES mid-burst at bot #7
  (16 ClientBegin done, right after the connected-stage far threads for bot_Misha).
- The frozen-state log = `C:\Games\...\gsc_hook.hang7.log` (309 lines; the tail = bot 7's
  BRIDGE completed, then silence; 0 HANG-watchdog lines — the watchdog covers only the load).
- bots_skill 1 = stable (bw99-101, final1: bots play/move/kill slowly). bots_skill 7 = hang.
- The same freeze = with bots_debug 1 AND 0, with and without the env traces → not log spam.
- The freeze point = right when the hard-skill bots start SHOOTING (the botaction
  "+attack" flood hits the setarchive dispatcher → dll → the engine's attack → damage
  callbacks). Suspects: (a) the dll's BotAction handler re-entrancy, (b) the varpool
  allocator (0x4d8b50) walking a chain during the deferred store (0x4d9ab0/0x4d9220) for
  the flood of new pair lookups, (c) the damage-callback stock chain re-entering our
  soften/unpatch sites.
- The diag angle: run with bots_skill 7 + `TEKNO_BOT_TRACE=1` and watch WHICH op =
  the last DISPATCH before the freeze; also try `bots_skill 11` (= Bot Warfare's own 1
  = the lowest of their scale) to see if the aggression LEVEL matters vs the flood.
- The kill reward works: bots 8/9 scored 100 = one kill each at skill 1.

## HANG REPORT (skill 7) — БОЛЬШАЯ ЧАСТЬ РАЗГАДАНА (session 2026-12-24, вечер)

### Что найдено (все факты проверены прогонами)
- Фриз — НЕ краш и НЕ flood: это 25-секундная ОСТАНОВКА VM (svs.time замирает ровно на 10000 = конец prematch), затем сервер продолжает. Оригинальный hang7 = тот же стоп, но наблюдатель убил сервер во время стопа.
- Воспроизводится даже с `bots_add 0` — бот-бой не при чём. НЕ воспроизводится на ванили без нашего d3d9.dll (RPM-проба: у ванили codecur прыгает, у нас ходит по кругу в 150-байтовом окне bytecode).
- Детектор: `loader/hangwatch2.c` (НОВЫЙ ФАЙЛ, подключён в d3d9.c EarlyInstall, GSC_HANGWATCH2=0 выкл): поллит svs.time; 5 с тишины -> дамп всех тредов + EIP-ресемплы + VM globals (scriptId/funcId/depth/codecur) + farfn-кольцо + farfn/sec в ОТДЕЛЬНЫЙ `gsc_hook.hangdump.log` (свой HANDLE, без log-локов). Live-дамп живого процесса: %TEMP%/rpm2-4.ps1 (ReadProcessMemory; rizin-attach УБИВАЕТ процесс!).
- Байткод зависшего цикла декодирован по xsk-таблицам (decode2.py в %TEMP%): `85 28 00` = OP_CallBuiltin1 **isdefined** + JumpOnTrue/False — isdefined-heavy цикл в 150-байтовом окне, codecur ползёт ~3 байта/5 с. farfn rate при фризе = 0 (примечание: 0x4d6800 резолвит только НЕЗАПАТЧЕННЫЕ сайты — "нет farfn" НЕ значит "нет far-call"!).
- БИСЕКТ (dvar-гейты в _tekno_entry/_bot.gsc, по умолчанию инертны): стоп требует ТРЁХ тредов handleBots ОДНОВРЕМЕННО: teamBots + diffBots + addBots. Все одиночки и пары чистые. Старт стопа = истечение `bot_wait_for_host()` (10 c) -> первый тик addBots_loop -> svs.time ровно 10000.
- GSC-ловушки сессии: (1) в GSC нет `int`/блоков с декларациями; (2) однострочный `if (cond) far::call(...);` ломает парсер (ошибка "expected ';', got '{'" указывает на СЛЕДУЮЩУЮ функцию!); (3) при ошибке компиляции лоадер молча подсовывает СТАРЫЙ кэш — проверять "ERROR in maps/mp/bots/_bot" И размер "(new script, N bytes)" в каждом прогоне; (4) printconsole в моде = `setarchive("printconsole", msg)`, не прямой вызов; (5) bash-консоль блокируется лаунчером — юзать hangrun.bat/hangkill.bat (cmd start /b, %TEMP%).

### Сделано (MITIGATION, не полный фикс)
- Стаггер manage-лупов в _bot.gsc: diffBots = wait 0.5 перед циклом, addBots = wait 1.0 перед bot_wait_for_host.
- РЕЗУЛЬТАТ (smoke/hang7-final): skill 7 + 10 ботов: ПЕРМАНЕНТНОГО висения НЕТ; ОДИН стоп ~25 с на старте раунда, затем ВСЕ 10 ботов входят/воюют/респавнятся (20 ClientBegin, 10 BRIDGE, 18 weapon selects, HB хартбит players=10).
- server.cfg возвращён на bots_skill 1 (стабильный режим юзера). Диаг-гейты оставлены в коде (инертны без dvars): bots_diag_noinit, skip_bwinit/chat/menu/wp, skip_burst, skip_g1/g2, g5/g6/g7/g8, skip_team/diff/add/teamdiff + bw_hb_diag (хартбит 0.5с x200, печатает level.players.size).

### ПАРАЛЛЕЛЬНЫЙ АУДИТ ОРИГА (4 агента, evening #4) + статус
- Агенты сверили все файлы с оригом (iw5bw-orig в %TEMP). _bot_script = ЧИСТЫЙ порт (1 дельта = наш default-fill). _bot_internal = чист (yield'ы целы, spawned() 1:1).
- НАЙДЕНО И ИСПРАВЛЕНО в _bot.gsc: (1) case-drift колбэков урона/убийства (onDamage_internal -> ondamage_internal и т.д. - 4 сайта; GSC кейс-инсензитивен, так что это было неонкой); (2) added_bot() звал несуществующие _bot_internal::added_bot/_bot_script::added_bot -> исправлено на added_internal/added_script (они теперь РЕАЛЬНО выполняются, pers["bots"] сеется); (3) два фантомных треда bw_connected_bot в бридже удалены; (4) level addBots() восстановлен в handleBots (потерян при правке гейтов).
- ГЛАШЕНО: chat/menu иниты OFF по умолчанию (bots_chat/bots_menu/bots_wp_editor dvars) - они звали несуществующие сток-функции (saveheadicon/doquickmessage/createfontstring/setpoint/setparent) = класс VM-ghost broken far-calls.
- СТАТУС: висение ОСТАЛОСЬ, но данные решающие: ВСЕ зависимости крутятся в ОДНОМ месте: scriptId=0xC (сток-скрипт из ранних загрузок), funcId=0xC8, codecur 0x22D44FD2-51F1 (окно слегка плавает), resamples = CRT + 0x4DAA90 (SL lookup). НЕ зависит ни от одного GSC-фикса -> крутится СТОК-байткод, достижимый только при бот-клиентах + prematch.
- СЛЕДУЮЩИЙ ШАГ (точный): декодировать байткод сток-скрипта 12 в регионе codecur (decode2.py в %TEMP% + живой дамп 1КБ) -> назвать сток-цикл -> выбрать рычаг: (a) найти что должен нотифаить/писать мод чтобы цикл вышел, (b) перехватить конкретную сток-функцию через import/link machinery, (c) запретить ботам попадать в этот путь.
- ВАЖНО для отладки: hangrun.bat теперь содержит +start_map_rotate (его отсутствие = фейковые предбут-фризы).

### ЭКСПЕРИМЕНТ ОВЕРРАЙДА: _damage ИСКЛЮЧЕН ( evening #5)
- Оверрайд _damage сработал механически: наша копия скомпилилась и загрузилась в блок 0x22D80000 ("NEW script maps/mp/gametypes/_damage ... block 22D80000").
- НО спин ОСТАЛСЯ на 0x22D4515B при том же scriptId=0xC funcId=0xC8 -> _damage НЕ владелец спин-региона (его старый код освободился, регион занял другой сток-скрипт). Оверрайд отключен (файл удалён из custom_scripts, шаблон + _damage_new остаются в dist/overrides).
- ОСТАЛОСЬ: назвать скрипт-владелец 0x22D45xxx. Процедура: (а) живой дамп контейнера скрипт-объектов (Scr_LoadScript 0x4D6F30 возвращает ноду; контейнер = из её тела), (б) ИЛИ: лог в HookFindAsset/LoadScriptHook: после загрузки КАЖДОГО сток-скрипта печатать (name, codeptr, codelen) - тогда при след. фризе codecur 0x22D4515B сразу даст имя, (в) ИЛИ sweep-тест: оверрайдить кандидатов по очереди (следующие после _damage: скрипты, чей код лёг в 0x22D4xxxx = загруженные после utility).
- funcId=0xC8 = каноническая строка "perk_scavengerMode" (пул) - ВМ-фрейм фиксирует ПОСЛЕДНЮЮ активность, не обязательно вращающийся скрипт.

### ПЛАН ЮЗЕРА: ОВЕРРАЙД СТОК-СКРИПТА ( evening #4 финал) - ЗАГОТОВКА ГОТОВА
- dist/custom_scripts/maps/mp/gametypes/overrides/_damage_override.gsc = шаблон (минимальное содержание + делегация в _damage_new) + _damage_new.gsc = полная сток-копия как цель делегации.
- ВКЛЮЧЕНИЕ: скопировать шаблон в custom_scripts/maps/mp/gametypes/_damage.gsc -> фетч-хук лоадера скомпилит и отдаст НАШУ версию вместо FF (механизм тот же, что для мод-скриптов).
- ВАЖНО ПЕРЕД ВКЛЮЧЕНИЕМ: (1) точно назвать владельца codecur 0x22D44FD2 (scriptId 0xC; процедуру см. выше - список скриптов через Scr_LoadScript 0x4D6F30 возвращает ноду; 0x1BF84C0 оказался НЕ списком скриптов); (2) декодировать функцию на codecur (decode2.py) - в оверрайде СТАББИТЬ именно её (пустое тело), а не делегировать (иначе цикл останется в нашей копии!); (3) помня: наша копия компилится НАШИМ xsk - стек/байткод может отличаться от FF-версии, что и есть цель (минимальный код = меньше шансов на клин).
- Скрипт 12 по name-pool декоду - вероятно maps/mp/gametypes/_damage (строки _globallogic/_damage подряд в пуле, но декод ненадежен - проверить по код-рейнджу!).

### ГЛАВНЫЙ ФАКТ СЕССИИ: noinit + 10 ботов = НОРМ ( evening #4)
- Ключевой тест, который долго не делали: bots_diag_noinit=1 + bots_add 10 -> сервер РАБОТАЕТ, висения НЕТ (подтверждено юзером "норм").
- => СТОП = ВЗАИМОДЕЙСТВИЕ ТРЕДОВ МОДА + БОТ-ЦЕПОЧЕК. Все прежние "чистые" бисект-прогоны были bots_add 0, все висящие - с ботами; выводы про "тройку team+diff+add" и "G2" - СОМНИТЕЛЬНЫ (конфаунд: G2-пары тестировались без ботов).
- ПРЕДБУТ-фризы "Executing server config" = в hangrun.bat НЕ БЫЛО +start_map_rotate (сервер ждал команду) - ДОБАВЛЕНО, это не флейк Tekno.
- След. шаг: G1+diff+add+bots 10 (минимальный боевой конфиг): если висит -> interaction в самих spawn-цепочках ботов -> тестировать bots_add 5 с полным инитом -> если чисто = wake-storm масштабируется с ботами -> стаггерить spawn-цепочки (разные spawn_time/джиттер на бота).
- Рабочий конфиг юзера на сейчас: noinit + 10 ботов (стоят, не воюют).

### ДОБИТЫЕ ФИКСЫ + СТАТУС ЛАГОВ ( evening #3 конец)
- БОТЫ ПОВОРАЧИВАЮТСЯ: do_botangles в _bw_adapter_tekno теперь вызывает НАТИВНЫЙ `self setplayerangles(angles)` (это engine method 0x82FB, рядом с setorigin 0x82F9 - юзер угадал). ucmd-байтовая запись из botcmd.c УДАЛЕНА (писала по неверным оффсетам -> дикие лаги). Прямые флоат-записи ps.view_angles из dll-помпы = СЛЕДУЮЩИЙ ШАГ (процедура: сервер жив + aim крутится -> %TEMP%/rmps.ps1 дважды с интервалом 4с -> diff ps_dump.txt -> 3 соседних float = view_angles; потом pump пишет флоаты, GSC setplayerangles убрать).
- ЛАГИ: (1) главный = 25-сек стоп на prematch_done (team+diff+add, см. выше) - НЕ ПОЛНОСТЬЮ починен, стаггер смягчил; (2) спавн/респаун лаги - надо смотреть отдельно (подозрев: спавн-логика стока с трассами + волны потоков на spawned_player). manage-лупы teamBots/diffBots/addBots: 1.5с -> 3с (меньше коллизий пробуждений).
- Логгирование: спам порезан (REACTSKIP/NEWTARGET/ANG/CONE/probe убраны; HB 0.5с, BOTT 4с). Синхронный WriteFile на каждую строку остаётся - если лаги продолжатся, включить GSC_LOGLINE_ASYNC=1 (осторожно: async writer вешал загрузку карт 2026-12-22, см. hook_core.h).

### РЕШЕНО: корень "не стреляют" = UNDEFINED skill-поля ( evening #3)
- Проба трасс была МЕТОДОЛОГИЧЕСКИ неверной: origin+10 внутри собственного хитбокса + ignore=undefined -> "hit at start". Правильная трасса (geteye -> j_head цели, ignore=цель) даёт РАЗНЫЕ frac = трассы РАБОТАЮТ (режутся стенами как положено). Теория "сломанных трасс" ОТЗЫВАЕТСЯ.
- НАСТОЯЩИЙ КОРЕНЬ: `skill.fov` / `init_react_time` / др. поля = UNDEFINED у живых ботов (difficulty() ставит поля только когда diffBots уже выставил skill.base; до тех пор switch ничего не пишет) -> в target_loop фильтр `getConeDotForward(...) >= myFov` с undefined fov = всегда false -> НОЛЬ целей -> боты не целятся/не стреляют вообще (в т.ч. в человека).
- ФИКС: default-заполнение всех skill-полей в difficulty() перед wait 5 (fov=0.5, init_react=500, dist_max=100000, ...). После фикса: NEWTARGET печатаются, BOTT показывает H (человек) как цель нескольких ботов. Диагностика BOTT/HB/NEWTARGET/REACTSKIP остаётся в коде (инертна в логе без трейса, гейтится dvar'ами - см. выше).
- Смок-скрипты boot-фризов "Executing server config" - дважды подряд НЕ связаны с правками: быстрые kill/restart циклы (5 за 10 мин) клинят Tekno online-services сессию; кулдаун ~2 мин перед рестартом лечит. hangrun.bat/hangkill.bat в %TEMP%.

### НОВОЕ: боты не стреляют — ноль целей (BOTT-диагностика, session evening #2)
- Симптом юзера: "боты тупят, в меня не стреляют" на skill 1/3. Диагностика bw_hb_diag (BOTT-строки в логе): **ВСЕ 10 ботов имеют ПУСТОЙ self.bot.target на каждом тике** (BOTT ..........), при ЗДОРОВОЙ burst-системе (c=5/18, q=0 — waittill-парковки bw_target не при чём).
- Значит `target_loop` (_bot_internal ~1682-1900) не принимает НИКОГО: цепочка фильтров = team -> sessionstate=="playing" -> isreallyalive -> FOV (conedot vs skill.fov) -> dist_max -> **bullettracepassed/SmokeTrace**. Главный подозреваемый: **трассы-билтины (bullettracepassed/bullettrace) на Tekno всегда false** -> ни одна цель не проходит проверку видимости. Побочно это же объясняет "тупят": walk/waypoints тоже используют трассы.
- Хартбит-диагностика остаётся в _bot.gsc (bw_hb_diag: BOTT + c/limit/q каждые 2 с; 400 итераций).
- Проверка следующей сессии: one-shot GSC-тред, вызывающий bullettracepassed(bots[0].origin + (0,0,10), bots[1].origin + (0,0,10), false, undefined) и печатающий результат через setarchive printconsole. Если false на открытой позиции -> чинить: найти у билтина рабочую сигнатуру (может 4-й параметр ignore-entnum обязателен/другой тип) или подменить на свою GSC-реализацию (простая checktrace черезbullettrace + сравнение position).
- Также: mid-game стоп #4 (svs.time 628350, после ротации, 12 игроков) — тот же codecur-регион 0x22D44FDx при ДРУГОМ scriptId (0x119) — scriptId в VM frame = НЕ вращающийся скрипт; регион кода один и тот же между эпизодами.

### Next session (точечный добив)
1. Спиннер = тройка team+diff+add на первом тике после host-wait. След. шаг: пер-итерационный printconsole (первые N итераций) в addBots_loop/teamBots_loop/diffBots_loop — последний принт перед стопом назовёт цикл.
2. Проверить `level.players` в момент СТАРТА host-wait на пустом сервере (возможно undefined до первого коннекта; bot_wait_for_host крутит while(!isdefined(level.players)) wait 0.05 — кандидат-триггер; с ботами HB видел players=10 уже до 10000).
3. Инструменты на месте: hangwatch2 (авто-дампы), %TEMP%/rpm*.ps1, hangrun.bat/hangkill.bat, decode2.py, smoke/hang7-final (лог+дампы).

## Also fixed this session (already committed to dist/loader)
- port_iw5bw.py rename tables lowercased; coll_plans keys preserved (bw_onplayerspawned disambiguated manually after each full re-port — the lowercase pass breaks the KEY matching; needs a port-script fix: keys stay source-cased, only VALUES lowercase)
- The mecha/burst/P-mark/D-mark litter: WIPED by the final full re-port (fresh upstream files)
- `_bot_script.gsc:1949` gameflagwait inlined (survives re-port? NO — manual edit, re-apply via tekno_patch ideally)
- array_thread → local turret loop in `_bot.gsc` (manual, re-applies after re-port via tekno_patch ideally)

## SESSION 2026-12-24 evening #6 — ОБА КОРНЯ НАЙДЕНЫ И ПОЧИНЕНЫ

### 1. 25-с СТОП НА PREMATCH (skill-7 hang, "лаг при запуске ботов") = VEST SPIN — FIX
- Спин-регион декодирован НОВЫМ тулом tools/diag/disasm_range.py (полный дизасм .code
  блока с таблицей размеров из xsk disassembler; ботлуп = jumpback 0x51F0 -> 0x5155).
- Владелец = НАШ _bot_script (блок 22D40000!), функция bot_box_think_loop, тело =
  `for (i=0; i<level.vest_boxes.size; i++)`. Прежняя атрибуция "сток scriptId=0xC" в
  hangdump-гипотезах — ОШИБКА (scriptId в VM-фрейме ненадёжен, codecur-блок надёжен).
- Корень: level.vest_boxes определялся ТОЛЬКО в auditModels(), который задгейтнут
  (bots_main_audit_models, 20Hz getentarray валил VM). undefined.size -> undefined ->
  `i < undefined` не завершается -> hot infinite loop без единого wait -> фрейм стоит
  ~25 с, пока локальный стек треда не переполнится и VM не убьёт тред.
  Тред bot_box_think стартует из start_bot_threads ровно по prematch_done = svs.time
  10000 = точка всех 13 фризов из hangdump. bots_play_killstreak=1 (дефолт).
- FIX: `level.vest_boxes = [];` ВЫШЕ гейта в auditModels() + self-heal гейты перед
  обоими vest_boxes-циклами в _bot_script (bot_box_think_loop, bot_equipment_kill_think_loop).
  Закреплено в port_iw5bw.py tekno_patch (правила 6/6b).
- Второй массив-ловушка проверен sweep'ом: scramblers/mines инициализирует сток
  (_spawnlogic.gsc:572, _weapons.gsc:154); bombzones/flags/radios — геймитные пути
  (same-as-upstream); littlebirds — сток на использование.

### 2. ВЫЛЕТ ПОСЛЕ РОТАЦИИ КАРТЫ (0x4DECA6 @0x22E8314E) = ROTATION GHOST — FIX
- Сигнатура была детерминированная: креш на map load #2 при первом спавне
  (buildweaponname, codecur 0x22D285F6 = _bw_stock_local+0x85F6, far-call сайт
  common_scripts/utility::is_later_in_alphabet). Фарринг держал 0x22BFxxxx =
  зоны сток-скриптов MAP LOAD #1, освобождённые ротацией.
- Механизм: (a) замыкание локализатора неполно — 170 distinct far-сайтов
  _bw_stock_local целили в сток; (b) НЕКВАЛИФИЦИРОВАННЫЕ вызовы внутри
  _bw_stock_local компилятор binds к СТОК-gscbin (не к нашему файлу!), так что
  даже добавленные тела не перебиндивались; (c) после ротации пары varpool
  держат адреса load #1 -> VM прыгает в освобождённую зону.
- FIX (tools/bw_stock_local.py v2, ПОЛНОСТЬЮ переписан): сиды = I-записи .cache
  сайдкаров + квалифицированные сток-вызовы мода; ТРАНЗИТИВНОЕ замыкание с
  резолвом неоднозначностей (same-script > prior-binding из git HEAD >
  sidecar-evidence > PRIORITY); junk-скрипты (_unnamed/*, maps/_*) исключены;
  STUBS для отсутствующих в декомпиле (isingrindzone, 2x hostmigration);
  ГЛАВНОЕ: все вызовы emit-нутых имён переписываются в квалифицированную
  само-ссылку maps\mp\bots\_bw_stock_local::name( (определения в столбец 0 не
  трогаются). РЕЗУЛЬТАТ: 488 функций, 0 non-built far-целей из 2537 сайтов
  во всём моде (проверено по свежему .cache сайдкару).
- Вериф rotfix2 (3 мин, war, mp_dome, 10 ботов): ротация пройдена, 0 FAULT/CRASH,
  40 ClientBegin после load #2, 0 FROZEN. До фикса: 3/3 прогона падали
  (vestfix3m 17:25, rot2 17:28, rotfix 17:43 — все на том же сайте).

### Инструментарий
- tools/diag/disasm_range.py — дизасм диапазона .code блока (размеры из xsk
  disassembler.cpp: expr-jumps/jumpback = op+3±i16/u16, OP_jump = op+5+i32,
  far = op+4 (disp*4, ст.байт = thread-флаг), field = op+2, builtin-small = op+2,
  CallBuiltin = op+3 (count+id), строки = op+2). Функции — из F-записей сайдкара
  (оффсоты = blob 1:1, т.к. loader memcpy(cb, code, codeSize)).
- Прежние ошибки декода (decode2.py): старт не на границе инструкции + размеры
  как "total" в проходе с 1+s. Проверяй jumpback-формулу: target = index+3-operand.

### Остаток
- games_mp.log (киллфид) НЕ пишется с 12-22 (GameLogger ротация? отдельная тема).
- botcmd BAD TYPE type=5 op=botmeleeparams (x27 за 3 мин) — диспетчер отвергает
  melee-op; боты воюют стволами, нож не работает.
- bots_skill 7 не перепроверен после фикса (старый hang = этот же спин, должно быть чисто).
- Спавн-лаги 5/10 (join retry) не ревизитились отдельно.

## SESSION 2026-12-24 night — 17 ботов: исчерпание пулов переменных (ОТКРЫТО)
- 17 ботов + ротация: боты играют/убивают, НО через минуты-раунды VM: "exceeded maximum
  number of parent/child1 script variables" -> треды ботов умирают -> потом mono-2.0.dll
  креш (Tekno'вский GameLogger, eip 0x65A8E588 read @0x14, сторонний тред esp 0xC1738).
- Пулы движка декодированы (rizin): PARENT = 0x1CFBB00 (stride 8, free=0x18 @+4, аллокатор
  0x4d8b50, счётчики 0x1f17b38/3c), CHILD0/1 = 0x1D87B00 (stride 16, free=0x18 @+6, аллокатор
  0x4d89b0, регионы [0..0xC800)/[0xC800..0x19000), цепочка батчей по 8, free-bitmap 0x1f3bb60/8).
- Зонд (hangwatch2 H2PoolProbe каждые 30с -> gsc_hook.hangdump.log, GSC_HANGWATCH2 не гейтит):
  при 17 ботах mid-game БЕЗ ротации: parent 42660->43518 (+858/30с), child0 31606->32202,
  child1 31681->32198 из 51200. ~20 нод/с РОСТА = утечка/накопление в mid-game.
- Второй механизм: ошибка parent бьёт СРАЗУ после ротации при повторном наборе ботов ->
  ротация НЕ освобождает деревья переменных наших loader-built скриптов (самодельные
  хедеры обходят штатный unload-walk) — проверить.
- ВНЕШНИЙ RPM у Tekno ЗАБЛОКИРОВАН (svs.time @0x049EB680 не читается снаружи, как и
  ризин-аттач) — мерить только ин-процессом (H2PoolProbe).
- sv_maxclients: домен Tekno 1..18 (20 отвергнут) -> 17 ботов + юзер = 18 слотов, ботфилл
  держит 1 свободный -> юзер в игре = 16 ботов. Хочешь 17+юзер — патчить домен (не сегодня).
- server.cfg: bots_add 10->17 (cfg перебивал +set командной строки! dvar читается пумпой живьём).
- Next: (1) счётчик GSC-тредов на бота в H2PoolProbe (рост = тредовая утечка: искать треды
  без endon в нашем порту vs апстрим), (2) walk level-полей до/после ротации, (3) если
  capacity — анализ init-а цепочек и расширение пулов (статик .data, рискованно).
- Статус для юзера пока: 17 ботов = играбельно до первых ротаций, потом деградация
  (часть ботов встаёт). 12-14 ботов = стабильные долгие сессии.

## SESSION 2026-12-24 late night — ПУЛЫ ПЕРЕМЕННЫХ: полная карта
- Типы нод (byte+6): 00=?, 01=24к (макс-масса), 02=4.9к, 04=1.1к, 05=1к, 06=19к, 09=440,
  0C=3.2к, FREE=0x18. Нода 16Б: +0 parent(u16), +2/+4 = child0/child1 ссылки (u16), +8=value.
- ТРИ независимых пула-пространства ссылок (parent 8Б@0x1CFBB00, child0/1 16Б@0x1D87B00,
  регионы 0xC800) = три поля ссылок ОДНОГО дерева переменных (parent/left/right).
- 17 ботов: базовая линия ~31-32к живых нод; spawn-storm burst +29к за <=30с -> child1
  до 49863/51200 (97%); при исчерпании VM заклинивает (4 фриза подряд на svs.time~98150 =
  prematch-энд каждой ротации), "exceeded maximum number of parent/child1 script variables",
  потом ГАРАНТИРОВАННЫЙ креш mono-2.0.dll (Tekno GameLogger, 0x65A8E588 read @0x14).
- Гост (farring 0x22BFxxxx) при исчерпании = СИМПТОМ: ломается SL/pair-механизм резолвера
  сам (сайты стока патчатся шаблон-зоной). НЕ наш far-call баг — после квал-фикса
  non-built far-целей 0.
- Ротация пулы ЧИСТИТ (43.5к->21.9к parent) — НЕ утечка ротации. Утечка = mid-game рост
  ~20 нод/с (колеблется с событиями: -321/+600 за 30с тик).
- Реальный потолок ниже 51200: ошибки били при child0 hint 36713/36714 (hint = high-water).
  Вопрос открыт: цепочка цепляет только часть региона? bitmap 0x1f3bb60 покрывает 65536 бит.
- Инструмент: H2PoolProbe в hangwatch2 (каждые 30с: parent/child usage + types histogram +
  ROOTS attribution walk (parent-link до корня, top-8 бакетов) + svs.time). Ещё НЕ давал
  данных (сессии падали раньше) — ПЕРВЫЙ ПРИОРИТЕТ следующей сессии: roots-серия на
  13 ботах 30+ мин, бакет с ростом = владелец утечки.
- sv_maxclients домен Tekno 1..18. server.cfg: bots_add 13 (стабильный) — 17 вернуть
  после фикса утечки/расширения пулов.

## SESSION FINAL (ночь 3) — NO-MONO ЭКСПЕРИМЕНТ: 3 способа, все упёрлись
1. Переименовать InfinityScript.dll -> TeknoMW3S пишет "Could not load..." (printf, НЕ
   MessageBox — это Com_Error движка через 0x10001b10 -> 0x4A6660!) и ЗАВИСАЕТ на загрузке
   (игровой тред в win32u-wait, стек TeknoMW3S).
2. Статический патч failure-пути (файл 0xB27E, 109 байт: обнулить [ebp-0x30]/image/Shutdown,
   NOP-пад до 0x1000beeb, esp-баланс 11 push = 0x2C сходится) -> патч верный, НО сервер
   крашится дальше (следующие NULL-deref слои TeknoMW3S — цепочка глубже).
3. IAT-хук из лоадера (loader/nomono.c, TEKNO_NOMONO=1): 15 mono-импортов TeknoMW3S ->
   заглушки (assembly_open -> 0x0A000001, get_image -> 0x0A000002, search_in_image/runtime_invoke
   -> NULL). BOOT ПРОХОДИТ ЧИСТО (16 скриптов, 0 ошибок, fake handle в логе!) — НО ЗАГРУЗКА
   МАПА ВСЁ РАВНО ВИСНЕТ: TeknoMW3S ждёт ВНУТРЕННИЙ сигнал своего скриптового подсистемы
   (не mono-импорт — поток/handshake). Вывод: mono-слой вшит в load-path TeknoMW3S глубоко,
   полное отключение = полная RE потоков TeknoMW3S.dll. Код оставлен (env-gated OFF) для
   будущей сессии с rizin-обходом потоков TeknoMW3S.
- РАБОЧИЙ РЕЖИМ ВОССТАНОВЛЕН: InfinityScript грузится штатно, 13 ботов, 0 ошибок.
- ВАЖНЫЙ ПРОТОКОЛ (user catch): сервер = iw5mp_server.exe (лаунчер = бутстраппер!) +
  клиент юзера тоже грузит наш d3d9.dll и пишет в те же логи. server_restart.ps1 убивает
  и то и то (фильтр *Tekno* + *iw5*), верифицирует деплой dll, -NoMono/-Bots/-Map свитчи.
- ТЕКУЩИЙ ПОТОЛОК БОТОВ на стоковых пулах: 13 ботов = ~79% parent после ротации
  (56.4k/71.7k), 1 ротация переживается, далее деградация. Долгие сессии = 10 ботов.
  17 ботов = ТОЛЬКО через релокацию child+parent пулов в свободный хвост .data
  (см. SESSION FINAL план выше).

## SESSION 2026-12-24 late night #2 — NOMONO РАБОТАЕТ + КОРЕНЬ ПУЛ-УТЕЧКИ НАЙДЕН И ЗАПАТЧЕН

### НОМОНО: финальная рабочая схема (nomono.c)
- IAT-хук 15 mono-импортов TeknoMW3S.dll + ДВА 1-байтовых патча jnz->jmp:
  1) `0x1000C19E` (SHM_FATAL_RVA): "Could not find one or more InfinityScript.SHManager methods."
  2) `0x1000BE7C` (ASM_NULL_RVA): "Could not load the %s assembly." — сразу после mono_domain_assembly_open.
- assembly_open -> NULL: image и все SHManager/GameInterface методы = NULL, search_in_image заглушен,
  SHManager-check пропущен патчем (1). Mono остаётся ЖИВЫМ, но полностью НЕИСПОЛЬЗУЕТСЯ — его
  GC/finalizer-тредам нечего фейлить. FAKE HANDLES БОЛЬШЕ НЕТ: crash_1.dmp (20:35) доказал, что
  mono-треды падали на фейках в РАНТАЙМЕ (C0000005 @mono+0xCE588 read @0x14), не только на exit.
- НЕ ПЫТАТЬСЯ вернуть NULL БЕЗ патча (2): TeknoMW3S имеет ВТОРОЙ фатал "Could not load the %s
  assembly." (форматная строка VA 0x100530B0, ref 0x1000BE7F) — сервер умрёт до SHManager-проверки.
- SHManager-интерфейс (из исходников github.com/S3VDITO/InfinityScript + дизасм init1 0x1000BE9E+):
  TeknoMW3S резолвит по дескрипторам "InfinityScript.SHManager:Initialize/Shutdown/LoadScript/
  RunFrame/HandleNotify/HandleCall/HandleSay/HandleServerCommand/HandleClientCommand/
  HandleClientConnect" через mono_method_desc_new+search_in_image, кладёт в глобалы 0x100691Ex,
  зовёт через runtime_invoke. GameInterface::* регистрируется как internal calls.
- Официальный репо teknogods/TeknoMW3 НЕ содержит исходников TeknoMW3S.dll (только лаунчер,
  master server, steam emu).

### ПУЛ-УТЕЧКА: КОРЕНЬ ДОКАЗАН ЧИСЛАМИ (H2PoolProbe расширён)
- Probe v2: parent chain walk (2 parity-региона, sentinel-heads = записи 0 и 1, chain
  word+0=prev/+2=next), histogram byte+4, depth-2 атрибуция level-дерева (имена полей через
  движковый FF-SL 0x4D7990(nameId@+8 u16) — работает: печатает "gametype", "cg_hudObjectiveTextScale").
- Формат parent-аллокатора 0x4d8b50: batch-курсор [0x1f3bb68] (окно 8, шаг 2 по чётности),
  потом двусвязная free-цепочка; Sys_Error("exceeded maximum number of parent script variables")
  ТОЛЬКО когда ОБЕ цепочки пусты. Child-аллокатор 0x4d89b0 — аналогично (head word[region*16+2]).
- parent free-node: 0x4d8d10 = decRef(word+0 u16); при ==0 -> byte+4=0x18 + вставка в chain.
  incRef = 0x4d8d00. Refcount-механика!
- ЭКСПЕРИМЕНТ: серверная команда "kick <num>" ВЫГРУЖАЕТ ДЕРЕВО КЛИЕНТА ЦЕЛИКОМ
  (used 30702 -> 15709, +15000 узлов в chain за один кик-батч!). А САМА РОТАЦИЯ и GSC-билтин
  kick() — НЕТ: каждая ротация оставляла ~18.5к узлов мёртвого груза (level-дерево пересоздаётся,
  маркер bw_gc_probe: "set (fresh level)" оба раза — SURVIVED не было).
- 0 ботов: базовая линия used=13.5к/71.6к, ротация ЧИСТАЯ (13505->13496->13400).

### ROTKICK (loader/rotkick.c, env TEKNO_ROTKICK=0 выкл): кик всех бот-слотов ПЕРЕД любым
- ХУКИ: НЕ in-place! У движка есть альтернативный вызов handler+4 (краш 0xC0000096 @+0x10).
  Вместо этого: cmd_function_t структуры в .data ищутся по паре (nameVA, handlerVA) и поле
  handler'а ПЕРЕЗАПИСЫВАЕТСЯ на cdecl-обёртку. Скан в ретрай-треде (структуры заполняются
  Cmd_AddCommand при SV init — EarlyInstall-скан находит 0/5!).
- Команды: map_rotate 0x4E4130 (gate: флаг 0x575D92C), start_map_rotate 0x4E4640,
  fast_restart 0x4E2940, map_restart 0x4E2990, map 0x4E5290. KickClientNum = 0x4E4720(num, reason)
  — cdecl, host-протекция и inactive-check внутри; кикаем ТОЛЬКО g_isBot-слоты.
- КРАШ-УРОКИ: (1) RotKickAll обязан гейтиться sv_running (0x1B7B424, +0x0C != 0) — стартовый
  мусор в svs.clients выглядит "активным" клиентом; (2) SV_MAXCLIENTS = 0x049EB68C (svs header,
  НЕ 0x0757D3E4 — вне образа); (3) Log ДО цикла киков (смерть молча = Log после цикла не писал).
- ZOMBIE SWEEP: SV_DropClient settles state ОДИН КАДР СПУСТЯ — in-wrapper свип дал "swept 0".
  Свип перенесён в entryhook.c (Hook-site 0x49F613 — новая карта, игровой поток):
  g_isBot-слоты с state 0/1/3 -> форс CS_FREE(0) + wipe name(0x670)/userinfo(0x20E94) +
  BotCmd_ClearSlot + g_isBot=0. БЕЗ свипа: SlotIsFree() (state==0 && adr_type==0 && name==0 &&
  userinfo==0 && !g_isBot) видел зомби занятыми -> долив садился на слоты 13+ и стагнировал на 5.
- РЕЗУЛЬТАТ: 3 ротации подряд при 13 ботах — 0 ошибок пулов, слоты переиспользуются 0-12.
- ВАЖНО: движок САМ re-prime'ит наши NA_BOT слоты на новой карте в state 3 (без ClientBegin) —
  поэтому свип форс-фрит state 3 тоже (но не 5 = реально играющие).

### GSC-мод (_bot.gsc)
- addBots(): guard `if (level.intermission) continue;` — не доливать в интермиссии.
- bw_init: маркер bw_gc_probe (SURVIVED/set fresh — тест переноса level-переменных).
- bots_main_kickBotsAtEnd default ON (setdvar в bw_init) — GSC-kick НЕ выгружает деревья,
  так что это паллиатив; настоящий лекарь — rotkick.

### ИНСТРУМЕНТ
- tools/rcon.ps1: Tekno external RCON (порт net_authPort 8766, -enable_b3) — UDP-клиент
  отвечает пусто (протокол Tekno не "rcon pass cmd" — не разобран; ротации руками из консоли).
- server_restart.ps1: -enable_rcon -enable_b3 +set rcon_password test123 +set net_authPort 8766.

### СЛЕДУЮЩИЕ ШАГИ
1. Долгий смок 30+ мин с 17 ботами + autorotation: rotkick+sweep держат ли пулы (H2PoolProbe).
2. RCON-протокол Tekno (снифф) — для автоматизации ротаций без консоли.
3. Mono-runtime краш (@mono+0xCE588) мог остаться и на NULL-assembly — наблюдать (старые краши
   были на фейках; NULL-путь mono не трогает вообще, теоретически чисто).
4. sv_maxclients домен 1..18 (Tekno clamp) — 17 ботов + юзер = нужен домен-патч в TeknoMW3S.

## SESSION 2026-12-25 evening — INFECT: бомбер через маркер + трап на зомби (11a6c24)
- Стрик 1 (бомбер): люди получают СТОКОВЫЙ airdrop-маркер (как 5/9), бросок -> наш клон
  watchairdropmarker (тело стоковое: threwairdropmarker/airdropdetonateonstuck/owner) ->
  своя активация (форма стокового airdropmarkeractivate: waittill explode ->
  isemped/isairdenied -> 0.05с) -> infx_jet_craterun на ПОЗИЦИИ МАРКЕРА (МиГ летит туда,
  куда упал маркер). Стоковый путь уводил бы маркер в doflyby = вертолёт-носитель.
  killstreakfuncs[helicopter] re-route оставлен как защитный fallback. Боты — instant.
- ЗОМБИ + ЯЩИК = ВЗРЫВ: axis-captor любого нашего ящика -> стоковая трап-цепочка:
  infx_crate_trap_explode (чемодан-бомба как в trapcratethink: bomb+killcament на
  bullettrace-точке пола) -> локализованный detonatetrap (swap на prop_suitcase_bomb,
  javelin_clu_lock, 1с пауза, cobra-death fx, radiusdamage 400/200/50 = килл credится
  ВЛАДЕЛЬЦУ ящика, deletecrate). chopper_fx[explode][death][cobra] грузится сток-инитом
  в каждом режиме (_killstreaks::init -> _helicopter::init -> makehelitype). detonatetrap
  сам владеет ящиком с ветки трапа — deletecrate НЕ шлёт "death", двойного делита нет.
- _bw_stock_local регенерирован (+71 строк: detonatetrap + play_sound_in_space), 640
  emitted; MISSING(10) = наши infx_* self-qualified вызовы + waittillmatch-шум — как было.
- Самотест: dvar infx_selftest (T+25 fake-marker explode -> craterun; T+30 трап на
  скрипт-модели). ВАЖНО: +set ЧЕРЕЗ TeknoMW3_Server_Launcher ДОХОДИТ (infxm2 подтвердил).
- LIVE: infxm1 — человек (S3VDIT0) в wild'е заработал 1, бросил маркер, ящик упал.
  infxm2 — самотест полный + bot_Boris/bot_Oleg ladder-1 инстант-прогоны, 0 крашей.
- Урок: в edit'е комментарий без if-блока = функция-гейт молча не работает; compile не
  ловит (код валиден), ловит только отсутствие print'а в логе.
