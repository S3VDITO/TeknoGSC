#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
port_iw5bw.py - mechanical part of the iw5_bot_warfare -> TeknoGSC port.

Copies the upstream mod files into dist/custom_scripts/maps/mp/bots/ and renames every
function whose name is an IW5 engine token (gsc-tool encodes such a name as a numeric
slot; the engine resolves the slot to the STOCK function, so the mod's own function would
never run - see README "Rules the engine enforces"). The rename is word-boundary exact and
covers: definitions, `thread name(`, plain calls `name(`, and function references `::name`.

Global renames (all files, same new name - GSC unqualified calls are same-file, qualified
calls go through `maps\\mp\\bots\\<file>::name` which the `::name` pattern covers):

  connected onPlayerKilled onPlayerConnect onDisconnect onWeaponFired doQuickMessage
  watchDisconnect drawPath onPlayerSpawned onDeath stance target aim canFire isInRange
  sprint knife reload frag fire isDefusing isPlanting isBombCarrier isInUse inLastStand
  inFinalStand GetHostPlayer isStrStart getperkupgrade loadoutallperks playerModelForWeapon

Per-file renames (each file's `init` gets a unique name because qualified cross-file calls
`maps\\mp\\bots\\_bot_chat::init()` must keep pointing at the right script):

  _bot.gsc        init -> bw_init
  _bot_chat.gsc   init -> bw_chat_init
  _menu.gsc       init -> bw_menu_init
  _wp_editor.gsc  init -> bw_wp_editor_init
  waypoints/_custom_map.gsc  main -> main_map

`fire` needs a manual negative lookbehind check: `canfire`/`presfire` are whole different
identifiers and the regex \\b handles them, but strings like "weapon_fired" are quoted and
never followed by `(` - safe by construction.

Run:  python tools/port_iw5bw.py            # copy + rename + verify
      python tools/port_iw5bw.py --verify   # only re-verify the names on disk
"""
import glob
import os
import re
import shutil
import subprocess
import sys

UPSTREAM = os.path.expandvars(r"%TEMP%\iw5bw\maps\mp\bots")
DST = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                   "dist", "custom_scripts", "maps", "mp", "bots")
GSC_TOOL = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                        "tools", "gsc-tool.exe")

# (old, new) applied to every file, case-sensitive, \b on the left, call-shaped on the right
GLOBAL_RENAMES = [
    ("connected", "bw_connected"),
    ("onPlayerKilled", "bw_onplayerkilled"),
    ("onPlayerConnect", "bw_onplayerconnect"),
    ("onDisconnect", "bw_ondisconnect"),
    ("onWeaponFired", "bw_onweaponfired"),
    ("doQuickMessage", "bw_doquickmessage"),
    ("watchDisconnect", "bw_watchdisconnect"),
    ("drawPath", "bw_drawpath"),
    ("onPlayerSpawned", "bw_onplayerspawned"),
    ("onDeath", "bw_ondeath"),
    ("stance", "bw_stance"),
    ("target", "bw_target"),
    ("aim", "bw_aim"),
    ("canFire", "bw_canfire"),
    ("isInRange", "bw_isinrange"),
    ("sprint", "bw_sprint"),
    ("knife", "bw_knife"),
    ("reload", "bw_reload"),
    ("frag", "bw_frag"),
    ("fire", "bw_fire"),
    ("isDefusing", "bw_isdefusing"),
    ("isPlanting", "bw_isplanting"),
    ("isBombCarrier", "bw_isbombcarrier"),
    ("isInUse", "bw_isinuse"),
    ("inLastStand", "bw_inlaststand"),
    ("inFinalStand", "bw_infinalstand"),
    ("GetHostPlayer", "bw_gethostplayer"),
    ("isStrStart", "bw_isstrstart"),
    ("getperkupgrade", "bw_getperkupgrade"),
    ("loadoutallperks", "bw_loadoutallperks"),
    ("playerModelForWeapon", "bw_playermodelforweapon"),
]

# file basename -> [(old, new), ...] applied before the global pass (init/main names differ per file)
FILE_RENAMES = {
    "_bot.gsc": [("init", "bw_init")],
    "_bot_chat.gsc": [("init", "bw_chat_init")],
    "_menu.gsc": [("init", "bw_menu_init")],
    "_wp_editor.gsc": [("init", "bw_wp_editor_init")],
    os.path.join("waypoints", "_custom_map.gsc"): [("main", "main_map")],
}

# qualified cross-file init/main call sites (text -> replacement), applied to every file
QUALIFIED_INIT_CALLS = [
    ("maps\\mp\\bots\\_bot::init(", "maps\\mp\\bots\\_bot::bw_init("),
    ("maps\\mp\\bots\\_bot_chat::init(", "maps\\mp\\bots\\_bot_chat::bw_chat_init("),
    ("maps\\mp\\bots\\_menu::init(", "maps\\mp\\bots\\_menu::bw_menu_init("),
    ("maps\\mp\\bots\\_wp_editor::init(", "maps\\mp\\bots\\_wp_editor::bw_wp_editor_init("),
    ("maps\\mp\\bots\\waypoints\\_custom_map::main(", "maps\\mp\\bots\\waypoints\\_custom_map::main_map("),
    ("scripts\\mp\\bots::init(", "maps\\mp\\bots\\_bot::bw_init("),   # upstream entry shim -> real script
]

CALL_RE = re.compile(r'\b([A-Za-z_][A-Za-z0-9_]*)\s*\(')
REF_RE = re.compile(r'::\s*([A-Za-z_][A-Za-z0-9_]*)\b')


def apply_renames(text, renames):
    # 1. verbatim qualified-call rewrites first (before the generic patterns touch them)
    for old, new in QUALIFIED_INIT_CALLS:
        text = text.replace(old, new)
    # 2. call sites `name(` -> `new(`
    names = {old: new for old, new in renames}

    def call_sub(m):
        n = m.group(1)
        return names[n] + "(" if n in names else m.group(0)

    text = CALL_RE.sub(call_sub, text)

    # 3. references `::name` -> `::new` (function-ref objects, e.g. level.callbackplayerkilled = ::onPlayerKilled)
    def ref_sub(m):
        n = m.group(1)
        return "::" + names[n] if n in names else m.group(0)

    text = REF_RE.sub(ref_sub, text)
    return text


def rename_map_for(path):
    renames = list(GLOBAL_RENAMES)
    rel = os.path.relpath(path, DST).replace("\\", "/")
    for key, extra in FILE_RENAMES.items():
        if rel.endswith(key.replace("\\", "/")):
            renames += extra
    return renames


def copy_and_rename():
    files = sorted(glob.glob(os.path.join(UPSTREAM, "*.gsc"))) + \
        sorted(glob.glob(os.path.join(UPSTREAM, "waypoints", "*.gsc")))
    if not files:
        sys.exit("upstream files not found under " + UPSTREAM)
    for src in files:
        rel = os.path.relpath(src, UPSTREAM)
        dst = os.path.join(DST, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        text = open(src, encoding="utf-8", errors="replace").read()
        text = apply_renames(text, rename_map_for(dst))
        with open(dst, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(text)
        print("ported %-38s (%d lines)" % (rel, text.count("\n") + 1))


def verify_names():
    """every function DEFINITION must be free of IW5 token/builtin/method names."""
    engine = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                          "third_party", "gsc-tool", "src", "gsc", "engine")
    table = re.compile(r'\{\s*(0x[0-9A-Fa-f]+),\s*"((?:[^"\\]|\\.)*)"\s*\}')
    reserved = {}
    for f in ("iw5_pc_token.cpp", "iw5_pc_func.cpp", "iw5_pc_meth.cpp"):
        for _id, name in table.findall(open(os.path.join(engine, f), encoding="utf-8", errors="replace").read()):
            reserved.setdefault(name.lower(), name)
    bad = 0
    for path in sorted(glob.glob(os.path.join(DST, "*.gsc"))) + \
            sorted(glob.glob(os.path.join(DST, "waypoints", "*.gsc"))):
        for n in re.findall(r'^([A-Za-z_][A-Za-z0-9_]*)\s*\(', open(path, encoding="utf-8", errors="replace").read(), re.M):
            if n.lower() in reserved:
                print("COLLISION %s: %s <- %s" % (os.path.basename(path), n, reserved[n.lower()]))
                bad += 1
    print("definitions: %s" % ("CLEAN" if not bad else "%d COLLISIONS" % bad))
    return bad


def compile_check():
    """gsc-tool must compile every ported file (catches syntax breaks from the rename).
    Staged in a temp dir: the game tree must not receive compile artifacts."""
    import tempfile
    stage = tempfile.mkdtemp(prefix="bw_port_stage_")
    for path in sorted(glob.glob(os.path.join(DST, "*.gsc"))) + \
            sorted(glob.glob(os.path.join(DST, "waypoints", "*.gsc"))):
        rel = os.path.relpath(path, DST)
        s = os.path.join(stage, "maps", "mp", "bots", rel)
        os.makedirs(os.path.dirname(s), exist_ok=True)
        shutil.copyfile(path, s)
    # the include closure: pre-compiled stock scripts (loader ships them under custom_scripts/stock)
    stock = os.path.abspath(os.path.join(DST, "..", "..", "..", "stock"))
    for b in sorted(glob.glob(os.path.join(stock, "**", "*.gscbin"), recursive=True)):
        rel = os.path.relpath(b, stock)
        s = os.path.join(stage, rel)
        os.makedirs(os.path.dirname(s), exist_ok=True)
        shutil.copyfile(b, s)
    proc = subprocess.run([GSC_TOOL, "-m", "comp", "-g", "iw5", "-s", "pc",
                          "-w", stage, "."],
                          cwd=stage, capture_output=True, text=True)
    out = proc.stdout + proc.stderr
    if proc.returncode != 0 or "[ERROR]" in out:
        print(out[-3000:])
        return 1
    fails = 0
    for path in sorted(glob.glob(os.path.join(DST, "*.gsc"))) + \
            sorted(glob.glob(os.path.join(DST, "waypoints", "*.gsc"))):
        rel = os.path.relpath(path, DST)
        gscbin = os.path.join(stage, "compiled", "iw5", "maps", "mp", "bots", rel[:-4] + ".gscbin")
        if not os.path.exists(gscbin):
            print("NO OUTPUT for %s" % rel)
            fails += 1
    print("compile check: %s" % ("FAILED" if fails or proc.returncode else "ALL OK"))
    return fails


TEKNO_WRAPPER = """/*
\tTEKNO: GSC switchtoweapon from a bot aborts the calling thread when the weapon is not in
\tps+0x274 (loader botcmd.c note), so every switch goes through the dll's weapon-select op:
\tsetarchive("botweapon", slot, name) -> usercmd+0x14, held until the engine commits the switch.
*/
botbuiltinbotweapon( weap )
{
\tsetarchive( "botweapon", self getentitynumber(), weap );
}

/*
\tReturns if the player is a bot.
*/"""


def tekno_patch():
    """apply every TeknoGSC-specific source patch after the mechanical rename pass"""
    p = os.path.join(DST, "_bot_utility.gsc")
    s = open(p, encoding="utf-8").read()

    # 1. is_bot(): pump bots carry no pers flags; their names always contain "bot"
    old = '\treturn ( ( isdefined( isBot ) && isBot ) || ( isdefined( isBotWarfare ) && isBotWarfare ) || issubstr( self getguid() + "", "bot" ) );'
    marker = "// TEKNO: the dll pump (bots_add dvar) spawns the bots"
    if marker not in s:
        new = ('\t// TEKNO: the dll pump (bots_add dvar) spawns the bots, so add_bot() never runs and no pers\n'
               '\t// flags are set at the is_bot() gate in bw_connected(). A pump bot\'s guid is zeros/xuid, but\n'
               '\t// its NAME always contains "bot" (addtestclient.c g_botTags: bot_Vasily, ...).\n'
               '\treturn ( ( isdefined( isBot ) && isBot ) || ( isdefined( isBotWarfare ) && isBotWarfare ) || issubstr( self getguid() + "", "bot" ) || issubstr( self.name, "bot" ) );')
        assert old in s, "is_bot drift"
        s = s.replace(old, new)

    # 2. switchtoweapon reroute (GSC switchtoweapon aborts the thread on Tekno)
    n = s.count("self switchtoweapon( ")
    if n and "botbuiltinbotweapon( weap )" not in s:
        anchor = "/*\n\tReturns if the player is a bot.\n*/"
        assert anchor in s, "wrapper anchor"
        s = s.replace(anchor, TEKNO_WRAPPER, 1)
    s = s.replace("self switchtoweapon( ", "self botbuiltinbotweapon( ")
    open(p, "w", encoding="utf-8", newline="\n").write(s)
    print("tekno_patch: %d switchtoweapon sites (_bot_utility)" % n)

    for f in ("_bot_internal.gsc", "_bot_script.gsc"):
        p2 = os.path.join(DST, f)
        s2 = open(p2, encoding="utf-8").read()
        n2 = s2.count("self switchtoweapon( ")
        s2 = s2.replace("self switchtoweapon( ", "self botbuiltinbotweapon( ")
        open(p2, "w", encoding="utf-8", newline="\n").write(s2)
        print("tekno_patch: %d switchtoweapon sites (%s)" % (n2, f))

    # 3. strip assert() statements (Tekno's assert slot is unverified; result unused)
    import glob as g
    n3 = 0
    for path in g.glob(os.path.join(DST, "*.gsc")) + g.glob(os.path.join(DST, "waypoints", "*.gsc")):
        s3 = open(path, encoding="utf-8").read()
        s3, c = re.subn(r"[ \t]*assert\([^\n]*\);[ \t]*\n", "", s3)
        if c:
            open(path, "w", encoding="utf-8", newline="\n").write(s3)
            n3 += c
    print("tekno_patch: %d asserts stripped" % n3)

    # 4. _custom_map: bots_wp_cur dispatch + cycle break (doTheCheck_ body)
    p4 = os.path.join(DST, "waypoints", "_custom_map.gsc")
    s4 = open(p4, encoding="utf-8").read()
    new_body = ('''main_map( mapname )
{
\t// TEKNO: upstream ships this as an empty template; the release pack fills it with one case
\t// per map. On Tekno the dispatch is a single far call into the selector the LOADER regenerates
\t// per running map (hook_core.h WriteWaypointSelector -> maps/mp/bots_wp_cur.gsc), so exactly
\t// ONE wps file loads instead of the whole pack (the engine resolves every import at load).
\t// The mapname argument is kept for upstream fidelity; the selector keys off the dvar/playlist.
\tmaps\\mp\\bots_wp_cur::load();
}''')
    s4 = re.sub(r"main_map\( mapname \)\n\{[^}]*\}", lambda mm: new_body, s4)
    i4 = s4.find("doTheCheck_()")
    if i4 != -1:
        j4 = s4.find("\n}", i4)
        s4 = s4[:i4] + "doTheCheck_()\n{\n\t// TEKNO: upstream body (a keyCodeToString easter egg) removed on TeknoMW3: it is the ONLY\n\t// import of this file from _bot_utility, and the pair _bot_utility <=> _custom_map is a load\n\t// cycle whose deferred import resolution corrupts the VM here (see tools/bw_bridge.py). The\n\t// export stays: _bot_internal.gsc imports doTheCheck_ and calls it 1-in-3.\n}" + s4[j4+2:]
    open(p4, "w", encoding="utf-8", newline="\n").write(s4)
    print("tekno_patch: _custom_map dispatch + cycle break")

    # 5. cross-file collision disambiguation (the engine's function table keys on the canonical
    #    name; same-named functions across our scripts overwrite each other's registrations)
    coll_plans = {
        "_bot.gsc": [("added", "added_bot"), ("bw_connected", "bw_connected_bot")],
        "_bot_internal.gsc": [("added", "added_internal"), ("bw_connected", "bw_connected_internal"),
                              ("onDamage", "ondamage_internal"), ("onKilled", "onkilled_internal"),
                              ("bw_onPlayerSpawned", "bw_onplayerspawned_internal")],
        "_bot_script.gsc": [("added", "added_script"), ("bw_connected", "bw_connected_script"),
                            ("onDamage", "ondamage_script"), ("onKilled", "onkilled_script")],
        "_wp_editor.gsc": [("bw_onPlayerSpawned", "bw_onplayerspawned_wp"), ("initHudElem", "inithudelem_wp")],
        "_menu.gsc": [("initHudElem", "inithudelem_menu")],
    }
    for cf, ren in coll_plans.items():
        cp = os.path.join(DST, cf)
        cs = open(cp, encoding="utf-8").read()
        for old, new in ren:
            cs = re.sub(r"\b%s\b" % re.escape(old), new, cs)
        open(cp, "w", encoding="utf-8", newline="\n").write(cs)
    qual = [
        ("maps\\mp\\bots\\_bot_internal::bw_connected(", "maps\\mp\\bots\\_bot_internal::bw_connected_internal("),
        ("maps\\mp\\bots\\_bot_script::bw_connected(", "maps\\mp\\bots\\_bot_script::bw_connected_script("),
        ("maps\\mp\\bots\\_bot_internal::onDamage(", "maps\\mp\\bots\\_bot_internal::onDamage_internal("),
        ("maps\\mp\\bots\\_bot_script::onDamage(", "maps\\mp\\bots\\_bot_script::onDamage_script("),
        ("maps\\mp\\bots\\_bot_internal::onKilled(", "maps\\mp\\bots\\_bot_internal::onKilled_internal("),
        ("maps\\mp\\bots\\_bot_script::onKilled(", "maps\\mp\\bots\\_bot_script::onKilled_script("),
        ("maps\\mp\\bots\\_bot_internal::added(", "maps\\mp\\bots\\_bot_internal::added_internal("),
        ("maps\\mp\\bots\\_bot_script::added(", "maps\\mp\\bots\\_bot_script::added_script("),
        ("maps\\mp\\bots\\_bot_internal::bw_onPlayerSpawned(", "maps\\mp\\bots\\_bot_internal::bw_onPlayerSpawned_internal("),
        ("maps\\mp\\bots\\_wp_editor::bw_onPlayerSpawned(", "maps\\mp\\bots\\_wp_editor::bw_onPlayerSpawned_wp("),
    ]
    for cp in g.glob(os.path.join(DST, "*.gsc")):
        cs = open(cp, encoding="utf-8").read()
        ch = False
        for old, new in qual:
            if old in cs: cs = cs.replace(old, new); ch = True
        if ch: open(cp, "w", encoding="utf-8", newline="\n").write(cs)
    print("tekno_patch: collisions disambiguated")

    # 6. audit gate (see the comment in the body) + vest spin fix:
    #    vest_boxes must exist even with the audit gated OFF - _bot_script
    #    iterates it unconditionally (bot_box_think_loop / bot_equipment_kill_think_loop);
    #    `.size` of undefined never terminates the for-loop = 25 s server-frame spin
    #    at prematch_done (hangdump codecur 0x22D4515x, session 2026-12-24 evening).
    p6 = os.path.join(DST, "_bot.gsc")
    s6 = open(p6, encoding="utf-8").read()
    o6 = "auditModels()\n{\n\tlevel.vest_boxes = [];"
    n6 = ("auditModels()\n{\n"
          "\t// TEKNO-FIX (vest spin): level.vest_boxes is iterated UNCONDITIONALLY by\n"
          "\t// _bot_script bot_box_think_loop + bot_equipment_kill_think_loop. Upstream\n"
          "\t// relies on auditModels() (always-on there) to create it; our dvar-gated\n"
          "\t// audit left it undefined and `.size` of undefined never terminates the\n"
          "\t// for-loop -> the whole server frame spun inside it (~25 s stall at\n"
          "\t// prematch_done, hangdump codecur 0x22D4515x = this loop's bytecode).\n"
          "\t// Create the empty list BEFORE the gate: the 20 Hz getentarray audit stays\n"
          "\t// dvar-gated OFF, but the invariant \"vest_boxes is an array\" is restored.\n"
          "\tlevel.vest_boxes = [];\n"
          "\n"
          "\t// TEKNO: auditModels' 20 Hz getentarray(\"script_model\") poll deterministically corrupts the VM\n"
          "\t// on the TeknoMW3 dedicated server when combined with updateTargetUpdateInterval's first\n"
          "\t// level-field writes (0x4DECA6; smoke h2a2/b3k: the minimal pair). The audit only feeds the\n"
          "\t// deployable-vest box list (vest_boxes) - cosmetic for one _bot_script kit path - so it is\n"
          "\t// dvar-gated OFF here; upstream keeps it always-on. Everything else in bw_init runs 1:1.\n"
          "\tif ( !getdvarint( \"bots_main_audit_models\" ) )\n"
          "\t{\n"
          "\t\treturn;\n"
          "\t}")
    if o6 in s6 and "bots_main_audit_models" not in s6:
        s6 = s6.replace(o6, n6)
        open(p6, "w", encoding="utf-8", newline="\n").write(s6)
        print("tekno_patch: audit gate + vest_boxes invariant in")

    # 6b. vest spin guards in _bot_script: self-heal before each vest_boxes for-loop
    p7 = os.path.join(DST, "_bot_script.gsc")
    s7 = open(p7, encoding="utf-8").read()
    o7 = "\tfor ( i = 0; i < level.vest_boxes.size; i++ )"
    n7 = ("\t// TEKNO-FIX (vest spin): never iterate a possibly-undefined list -\n"
          "\t// `.size` of undefined never terminates this loop (server-frame stall).\n"
          "\tif ( !isdefined( level.vest_boxes ) )\n"
          "\t{\n"
          "\t\tlevel.vest_boxes = [];\n"
          "\t}\n"
          "\tfor ( i = 0; i < level.vest_boxes.size; i++ )")
    c7 = s7.count(o7)
    if c7 and "TEKNO-FIX (vest spin)" not in s7:
        s7 = s7.replace(o7, n7)
        open(p7, "w", encoding="utf-8", newline="\n").write(s7)
        print("tekno_patch: %d vest_boxes guards in" % c7)


if __name__ == "__main__":
    if "--verify" in sys.argv or "--compile" in sys.argv:
        bad = verify_names()
        if "--compile" in sys.argv:
            bad += compile_check()
        sys.exit(1 if bad else 0)
    copy_and_rename()
    tekno_patch()
    bad = verify_names()
    sys.exit(1 if bad else 0)
