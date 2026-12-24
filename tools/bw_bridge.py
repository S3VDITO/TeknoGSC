#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
bw_bridge.py (final) - the stock-call bridge for the iw5bw port on TeknoMW3.

Root cause chain (established across smokes bc6..norm2): a DIRECT far call from a
loader-built script into a STOCK script jumps to a stale/garbage address (the engine
patches the site once at load with a displacement based on the stock function's zone
address; the zone re-organises as the map's own fastfile loads, and our foreign RX
blocks are never rebased) -> VM fetch from unmapped memory (0x4DECA6, read @0x22E8xxxx).
Calls into the mod's OWN scripts are safe (their code lives in our own RX blocks, which
never move). INDIRECT calls through function refs (scriptId+funcId id pairs) resolve per
call and are safe (the old Tekno port used [[ level.allies ]]() successfully).

This tool therefore:
  1. compiles the current sources and walks the disassembly to enumerate every stock
     (script, func) import per mod file (the compiler's own resolution = the authority);
  2. rewrites those call sites to `[[ level.bots_sr_<fld> ]]( args )` (never touching
     column-0 function definitions);
  3. regenerates maps/mp/bots/_bw_stock_bridge.gsc which registers the refs:
         level.bots_sr_<fld> = <script>::<func>;
  4. emits _preload.txt listing every stock script the bridge needs preloaded, so the
     refs resolve at bridge-init time (pre-gametype-chain); Scr_LoadScript only links a
     script, it does not run it, so preloading gametype scripts of OTHER modes is safe.
"""
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DST = os.path.join(REPO, "dist", "custom_scripts", "maps", "mp", "bots")
GSC_TOOL = os.path.join(REPO, "tools", "gsc-tool.exe")
FILES = ["_bot", "_bot_internal", "_bot_script", "_bot_utility", "_bot_chat", "_menu", "_wp_editor"]


def sanitize(key):
    return "bots_sr_" + re.sub(r"[^A-Za-z0-9]", "_", key)


def compile_and_walk():
    stage = tempfile.mkdtemp(prefix="bw_bridge_stage_")
    for path in sorted(glob.glob(os.path.join(DST, "*.gsc"))) + \
            sorted(glob.glob(os.path.join(DST, "waypoints", "*.gsc"))):
        rel = os.path.relpath(path, DST)
        s = os.path.join(stage, "maps", "mp", "bots", rel)
        os.makedirs(os.path.dirname(s), exist_ok=True)
        shutil.copyfile(path, s)
    stock = os.path.abspath(os.path.join(DST, "..", "..", "..", "stock"))
    for b in glob.glob(os.path.join(stock, "**", "*.gscbin"), recursive=True):
        rel = os.path.relpath(b, stock)
        s = os.path.join(stage, *rel.split(os.sep))
        os.makedirs(os.path.dirname(s), exist_ok=True)
        shutil.copyfile(b, s)
    r = subprocess.run([GSC_TOOL, "-m", "comp", "-g", "iw5", "-s", "pc", "-w", stage, "."],
                       cwd=stage, capture_output=True, text=True)
    out = r.stdout + r.stderr
    if r.returncode != 0 or "[ERROR]" in out:
        print(out[-3000:])
        sys.exit("bridge: base compile failed")
    imports = {}
    for f in FILES:
        gscbin = os.path.join(stage, "compiled", "iw5", "maps", "mp", "bots", f + ".gscbin")
        subprocess.run([GSC_TOOL, "-m", "disasm", "-g", "iw5", "-s", "pc", gscbin],
                       capture_output=True, text=True)
        asm = os.path.join(os.getcwd(), "disassembled", "iw5", f + ".gscasm")
        if not os.path.exists(asm):
            asm = os.path.join(stage, "disassembled", "iw5", f + ".gscasm")
        txt = open(asm, encoding="utf-8", errors="replace").read()
        pairs = set()
        # OP_ScriptFar<Kind> <script> <func> and OP_GetFarFunction <script> <func>: every
        # cross-script far call / function reference is enumerated by the compiler here.
        for m in re.finditer(r"OP_ScriptFar[A-Za-z]* ([a-z_/]+) ([A-Za-z0-9_]+)|OP_GetFarFunction ([a-z_/]+) ([A-Za-z0-9_]+)", txt):
            script, func = m.group(1) or m.group(3), m.group(2) or m.group(4)
            if not script.startswith("maps/mp/bots"):
                pairs.add((script, func))
        imports[f] = pairs
    return imports


def gen_bridge(pairs):
    lines = [
        "// _bw_stock_bridge.gsc - Tekno port: indirect stock-call bridge (see tools/bw_bridge.py).",
        "// Refs are (scriptId, funcId) pairs: resolved per call, immune to the stock-call",
        "// stale-displacement crash on loader-built scripts.",
        "",
        "bw_bridge_init()",
        "{",
        "\tlevel.bots_sr = [];",
    ]
    for script, func in sorted(pairs):
        key = "%s::%s" % (script, func)
        lines.append('\tlevel.bots_sr[ "%s" ] = %s::%s;' % (key, script.replace("/", "\\"), func))
    lines += ["}", ""]
    open(os.path.join(DST, "_bw_stock_bridge.gsc"), "w", encoding="utf-8", newline="\n").write("\n".join(lines))
    print("bridge refs:", len(pairs))


def rewrite(imports):
    for f, pairs in imports.items():
        path = os.path.join(DST, f + ".gsc")
        s = open(path, encoding="utf-8").read()
        n = 0
        for script, func in sorted(pairs, key=lambda p: -len(p[0])):
            key = "%s::%s" % (script, func)
            fld = sanitize(key)
            repl = '[[ level.%s ]]( ' % fld
            # qualified form first: maps\mp\_utility::isreallyalive(
            srcq = script.replace("/", "\\") + "::" + func + "("
            c = s.count(srcq)
            if c:
                s = s.replace(srcq, repl)
                n += c
            # unqualified form: func( - word boundary, never a column-0 definition
            pat = re.compile(r"(?<![:\w])%s\(" % re.escape(func))

            def sub(mm):
                pos = mm.start()
                ls = s.rfind("\n", 0, pos) + 1
                if s[ls:pos] == "":
                    return mm.group(0)   # column-0 = a function definition, keep
                return repl
            s, c2 = pat.subn(sub, s)
            n += c2
        open(path, "w", encoding="utf-8", newline="\n").write(s)
        print("rewrote %-16s %3d site(s)" % (f, n))


def gen_preload(pairs):
    scripts = sorted(set(script for script, _ in pairs))
    out = "\n".join(scripts) + "\n"
    for p in (os.path.join(REPO, "dist", "custom_scripts", "_preload.txt"),
              r"C:\Games\Call of Duty - Modern Warfare 3\custom_scripts\_preload.txt"):
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, "w", encoding="utf-8", newline="\n").write(out)
    print("preload scripts:", len(scripts))


if __name__ == "__main__":
    imports = compile_and_walk()
    allpairs = sorted(set(p for v in imports.values() for p in v))
    gen_bridge(allpairs)
    rewrite(imports)
    gen_preload(allpairs)
    print("done: %d stock functions bridged" % len(allpairs))
