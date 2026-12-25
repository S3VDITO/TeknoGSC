#!/usr/bin/env python3
"""Generate _bw_stock_local.gsc: local copies of every stock script function that the
iw5bw split (and _bw_stock_local itself) references, so the mod never far-calls into
stock scripts (stale varpool pairs after map rotation = the 0x4DECA6 ghost, smoke
rot2/vestfix3m 2026-12-24: crash at _bw_stock_local+0x85F6 buildweaponname ->
common_scripts/utility::is_later_in_alphabet, a site the closure had missed).

Seeding (v2):
  1. every far-import (I record) of the loader's .cache sidecars whose target script
     is NOT one of the loader-built scripts (the ground truth of the last build),
  2. qualified stock calls found in the mod split sources.
Then a transitive closure: each pulled function body is scanned for calls
(qualified `script::name(` and unqualified `name(`); unqualified names are resolved
same-script-first (matches the source's own binding context), then by priority, and
pulled from the stock tree. Engine builtins and names defined nowhere are skipped /
reported.

Run:  python tools/bw_stock_local.py
After it, recompile (python tools/port_iw5bw.py --compile), rebuild the cache
(server start), and re-check the new sidecar: repeat while non-built far targets
remain (usually converges in one pass).
"""
import re, sys, collections, glob, os

SRC = r"C:\Users\evgen\iw5-scripts"
REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(REPO, "dist", "custom_scripts", "maps", "mp", "bots", "_bw_stock_local.gsc")
CACHE = os.environ.get("TEKNO_CACHE",
    r"C:\Games\Call of Duty - Modern Warfare 3\custom_scripts\.cache\maps\mp\bots")
MODDIR = os.path.join(REPO, "dist", "custom_scripts", "maps", "mp", "bots")

# loader-built scripts: far calls into these are stable across rotations
BUILT = {"_bw_stock_local", "_bot", "_bot_utility", "_bot_script", "_bot_internal",
         "_bot_chat", "_menu", "_wp_editor", "_bw_adapter_tekno", "_bw_stock_bridge",
         "_bw_stub", "_tweakables", "_tekno_entry", "_custom_map", "bots_wp_cur", "wps_dome"}

# priority for ambiguous unqualified names (first match wins after same-script)
PRIORITY = ["maps/mp/_utility", "common_scripts/utility"]

def make_rank(home, evidence, prior):
    """sort key factory: the body's own script first, then the script the previously
    generated file bound the name to (runtime-proven), then last build's far-import
    evidence, then PRIORITY entries, then everything else."""
    def rank(script):
        if script == home: return (0, "")
        if prior and script in prior: return (1, "")
        if script in evidence: return (2, "")
        if script in PRIORITY: return (3, str(PRIORITY.index(script)))
        return (4, script)
    return rank

def load_prior_bindings():
    """func -> script from the last committed _bw_stock_local.gsc section headers"""
    prior = {}
    try:
        import subprocess
        out = subprocess.run(["git", "show", "HEAD:dist/custom_scripts/maps/mp/bots/_bw_stock_local.gsc"],
                             cwd=REPO, capture_output=True, text=True, encoding="utf-8", errors="replace")
        if out.returncode == 0:
            for m in re.finditer(r"^// --- ([a-z_/]+)::([a-z_0-9]+) ---", out.stdout, re.M):
                prior.setdefault(m.group(2), m.group(1))
    except OSError:
        pass
    return prior

# --------------------------------------------------------------- builtin names
def load_builtins():
    names = set()
    eng = os.path.join(REPO, "third_party", "gsc-tool", "src", "gsc", "engine")
    for tbl in ("iw5_pc_func.cpp", "iw5_pc_meth.cpp"):
        p = os.path.join(eng, tbl)
        if os.path.exists(p):
            for line in open(p, encoding="cp1252", errors="replace"):
                m = re.match(r'\s*\{\s*(?:0x[0-9A-Fa-f]+|\d+),\s*"(\w+)"\s*\}', line)
                if m: names.add(m.group(1).lower())
    return names

BUILTINS = load_builtins()
KEYWORDS = set("if else for while do switch case default return break continue foreach ter_op "
               "thread wait waittill waittillframeend notify endon size self level game "
               "level anim world const true false undefined emptyarray".split())

# decompiler junk + legacy (non-mp) duplicates that shadow the real scripts; the sidecar
# far-import evidence binds to maps/mp/gametypes/* etc., so these are never the right pick
JUNK_PREFIXES = ("_unnamed/", "maps/_", "scripts/_")

# functions the stock decompiled tree genuinely lacks (verified by grep): the mod calls
# them (the localizer rewrote the call sites to our script), the old build shipped them
# as dangling far imports on dead paths. Stubs keep every call site LOCAL and safe.
#   isingrindzone   - koth grind-zone check (war/dm never call it); false = conservative
#   waittillhostmigrationdone / waitlong... - host migration never runs on our dedicated
FORCE_STUBS = {
    "callback_vehicledamage": """
callback_vehicledamage( var_0, var_1, var_2, var_3, var_4, var_5, var_6, var_7, var_8, var_9, var_10, var_11 )
{
    // TEKNO-STUB: the airdrop-heli damage callback (the heli-kill reward cluster:
    // giverankxp/xpeventpopup/vehiclekilled/updatedamagefeedback) recursed to a GSC stack
    // overflow on this build. The crate heli is pure delivery - no heli-kill rewards; the
    // engine still explodes the heli at scripted thresholds and helidestroyed keeps the
    // drop-on-death behavior.
    return;
}
""",
    "setdamagestate": """
setdamagestate( var_0 )
{
    // TEKNO-STUB: vehicle damage-state engine method absent from the decompiled stock tree
    // and the compiler tables; record the state for the health logic (no visual stages)
    self.damagestate = var_0;
}
""",
}

STUBS = {
    "isingrindzone": """
isingrindzone()
{
    // TEKNO-STUB: not present in the decompiled stock tree; koth-only helper.
    return false;
}
""",
    "waittillhostmigrationdone": """
waittillhostmigrationdone()
{
    // TEKNO-STUB: _hostmigration.gsc is absent from the decompiled stock tree;
    // host migration never runs on the TeknoMW3 dedicated server.
}
""",
    "waitlongdurationwithgameendtimeupdate": """
waitlongdurationwithgameendtimeupdate()
{
    // TEKNO-STUB: _hostmigration.gsc is absent from the decompiled stock tree.
}
""",
}

# --------------------------------------------------------------- stock index
def build_index(evidence_scripts):
    """func name -> {script_id: path}, junk scripts excluded"""
    idx = collections.defaultdict(dict)
    for path in glob.glob(os.path.join(SRC, "**", "*.gsc"), recursive=True):
        rel = os.path.relpath(path, SRC).replace("\\", "/").lower()
        script = rel[:-len(".gsc")]
        if any(script.startswith(p) for p in JUNK_PREFIXES): continue
        try: s = open(path, encoding="utf-8", errors="replace").read()
        except OSError: continue
        for m in re.finditer(r"^([a-z_][a-z0-9_]*)\s*\(([^)]*)\)\s*$\n^\{", s, re.M):
            name = m.group(1).lower()
            if name not in idx: idx[name][script] = path
            else: idx[name].setdefault(script, path)
    return idx

def src_path(script):
    return os.path.join(SRC, *script.split("/")) + ".gsc"

def extract_func(path, func):
    """Return the verbatim text `func` in the gsc file, or None."""
    try: s = open(path, encoding="utf-8", errors="replace").read()
    except OSError: return None
    m = re.search(r"^%s\s*\(([^)]*)\)\s*\n\{" % re.escape(func), s, re.M | re.I)
    if not m: return None
    start = m.end() - 1  # at the opening '{'
    depth = 0; i = start; instr = None
    while i < len(s):
        c = s[i]
        if instr:
            if s.startswith(instr, i): i += len(instr); instr = None; continue
            i += 1; continue
        if c == '"' or c == "'": instr = c; i += 1; continue
        if s.startswith("//", i):
            nl = s.find("\n", i); i = nl + 1 if nl >= 0 else len(s); continue
        if s.startswith("/*", i):
            nl = s.find("*/", i); i = nl + 2 if nl >= 0 else len(s); continue
        if c == "{": depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0: return s[m.start():i+1]
        i += 1
    return None

# --------------------------------------------------------------- seeds
def norm_script(p):
    return p.replace("\\", "/").lower().strip("/")

def seeds_from_sidecars():
    pairs = set()
    if not os.path.isdir(CACHE): return pairs
    for f in sorted(glob.glob(os.path.join(CACHE, "*.imports"))):
        for line in open(f, encoding="cp1252", errors="replace"):
            if line.startswith("I "):
                p = line.split()
                scr, fn = norm_script(p[2]), p[3]
                if scr.split("/")[-1] not in BUILT:
                    pairs.add((scr, fn))
    return pairs

def evidence_scripts():
    """script ids the last build's far imports actually named (any target)"""
    ev = set()
    if not os.path.isdir(CACHE): return ev
    for f in sorted(glob.glob(os.path.join(CACHE, "*.imports"))):
        for line in open(f, encoding="cp1252", errors="replace"):
            if line.startswith("I "):
                ev.add(norm_script(line.split()[2]))
    return ev

def seeds_from_sources():
    """qualified stock calls in the mod split sources"""
    pairs = set()
    rx = re.compile(r"(maps|common_scripts|scripts)\\+[a-zA-Z_\\]+?::([a-z_][a-z0-9_]*)\s*\(", re.I)
    for path in glob.glob(os.path.join(MODDIR, "**", "*.gsc"), recursive=True):
        if path.endswith("_bw_stock_local.gsc"): continue
        s = open(path, encoding="utf-8", errors="replace").read()
        for m in rx.finditer(s):
            scr = norm_script(m.group(1) + m.group(0)[m.start(1):m.end(1)].join([])) if False else None
        # simpler second pass: capture the full qualified prefix
        rx2 = re.compile(r"((?:maps|common_scripts|scripts)\\+[a-zA-Z_\\]+)::([a-z_][a-z0-9_]*)\s*\(", re.I)
        for m in rx2.finditer(s):
            pathpart = norm_script(m.group(1))
            pairs.add((pathpart, m.group(2)))
    return pairs

# --------------------------------------------------------------- body scan
RX_QUAL = re.compile(r"(?:maps|common_scripts|scripts)\\+[a-zA-Z_\\]+::([a-z_][a-z0-9_]*)\s*\(", re.I)
RX_QUAL_FULL = re.compile(r"((?:maps|common_scripts|scripts)\\+[a-zA-Z_\\]+)::([a-z_][a-z0-9_]*)\s*\(", re.I)
RX_UNQUAL = re.compile(r"(?<![\w:.])([a-z_][a-z0-9_]*)\s*\(")

RX_BARE_REF = re.compile(r"::([a-z_][a-z0-9_]*)\b(?!\s*\()", re.I)

def scan_body(body, home_script):
    """yield (script_or_None, func) referenced by the body"""
    out = []
    for m in RX_QUAL_FULL.finditer(body):
        scr = norm_script(m.group(1))
        if scr.split("/")[-1] in BUILT: continue
        out.append((scr, m.group(2)))
    for m in RX_UNQUAL.finditer(body):
        name = m.group(1)
        if name in BUILTINS or name in KEYWORDS: continue
        out.append((None, name))
    # bare function REFERENCES ( ::name without a call paren - callback fields etc.):
    # if not pulled, the emitted body keeps an unresolvable ::ref and the compiler dies
    for m in RX_BARE_REF.finditer(body):
        name = m.group(1)
        if name in BUILTINS or name in KEYWORDS: continue
        out.append((None, name))
    return out

# --------------------------------------------------------------- closure
def main():
    ev = evidence_scripts()
    prior = load_prior_bindings()
    # qualified-call seeds: keep maps/mp/bots/_bw_stock_local::name (the localizer's
    # rewrite target - the name MUST exist in our file) but skip other built scripts
    seeds = seeds_from_sidecars() | {(s, f) for (s, f) in seeds_from_sources()
                                     if s.split("/")[-1] not in BUILT or s.endswith("_bw_stock_local")}
    print("seed pairs: %d (sidecar %d + sources %d)" % (len(seeds), len(seeds_from_sidecars()), len(seeds_from_sources())))

    INDEX = build_index(ev)
    emitted = {}          # func -> script (name uniqueness, first wins)
    bodies = []           # (script, func, body)
    work = collections.deque(sorted(seeds))
    seen = set(seeds)
    missing, ambiguous = [], []

    while work:
        script, func = work.popleft()
        key = (script, func)
        if func in emitted: continue
        if func in FORCE_STUBS:
            emitted[func] = "teknostub"
            bodies.append(("teknostub", func, FORCE_STUBS[func]))
            continue

        body = extract_func(src_path(script), func)
        if body is None:
            # same-script-first failed: try the other scripts defining this name
            cands = [s for s in INDEX.get(func, {}) if extract_func(src_path(s), func)]
            if cands:
                script = sorted(cands, key=make_rank(script, ev, prior))[0]
                ambiguous.append((func, script))
                body = extract_func(src_path(script), func)
            elif func in STUBS:
                script = "teknostub"
                body = STUBS[func]
            else:
                missing.append(key); continue
        emitted[func] = script
        bodies.append((script, func, body))
        rank = make_rank(script, ev, prior) if script != "teknostub" else (lambda s: (0, ""))
        for ref_script, ref_name in scan_body(body, script):
            if ref_name in emitted: continue
            if ref_script is None:
                if ref_name in FORCE_STUBS and ref_name not in emitted:
                    emitted[ref_name] = "teknostub"
                    bodies.append(("teknostub", ref_name, FORCE_STUBS[ref_name]))
                    continue

                cands = INDEX.get(ref_name)
                if not cands:
                    if ref_name in STUBS and ref_name not in emitted:
                        emitted[ref_name] = "teknostub"
                        bodies.append(("teknostub", ref_name, FORCE_STUBS[ref_name]))
                    elif ref_name in STUBS and ref_name not in emitted:
                        # engine methods absent from both the decompile and the builtin tables
                        # (setdamagestate / waittillmatch): emit the stub right here - the
                        # qualify pass below then binds every call site to it
                        emitted[ref_name] = "teknostub"
                        bodies.append(("teknostub", ref_name, STUBS[ref_name]))
                    elif ref_name not in BUILTINS:
                        missing.append((script, ref_name))
                    continue
                ref_script = sorted(cands, key=rank)[0]
                if len(cands) > 1:
                    ambiguous.append((ref_name, ref_script))
            nk = (ref_script, ref_name)
            if nk not in seen and ref_name not in emitted:
                seen.add(nk); work.append(nk)

    bodies.sort(key=lambda b: (b[0], b[1]))

    # QUALIFY every call to an emitted name so the compiler binds it to OUR script:
    # unqualified calls inside _bw_stock_local resolve against the staged stock gscbins
    # (gsc-tool prefers them over our .gsc), so plain definitions are not enough - the
    # rot2 crash proved the sites still bound far to maps/mp/_utility after the closure.
    prefix = "maps\\mp\\bots\\_bw_stock_local::"
    emitted_names = set(emitted)
    def qualify(body):
        # skip matches at the start of a line: those are our own function DEFINITIONS
        def repl(m):
            start = m.start()
            if start == 0 or body[start-1] == "\n":
                return m.group(0)
            return prefix + m.group("nm") + "("
        def repl_ref(m):
            start = m.start()
            if start == 0 or body[start-1] == "\n":
                return m.group(0)
            return prefix + m.group("nm")
        for name in emitted_names:
            rx_plain = re.compile(r"(?<!::)\b(?P<nm>%s)\s*\(" % re.escape(name))
            body = rx_plain.sub(repl, body)
            rx_qual = re.compile(r"(?:maps|common_scripts|scripts)\\+[a-zA-Z_\\]+::\b(?P<nm>%s)\s*\(" % re.escape(name))
            body = rx_qual.sub(repl, body)
            # bare ::refs (function-pointer fields, e.g. specialdamagecallback = ::cb)
            rx_ref = re.compile(r"::(?P<nm>%s)\b(?!\s*\()" % re.escape(name))
            body = rx_ref.sub(repl_ref, body)
        return body
    bodies = [(s, f, qualify(b)) for (s, f, b) in bodies]
    out = ["// _bw_stock_local.gsc - LOCAL copies of stock script functions used by the iw5bw split.",
           "// Generated by tools/bw_stock_local.py (transitive closure; seeds = .cache sidecar far-imports",
           "// + qualified stock calls in the mod split). The TeknoMW3 loader cannot far-call stock scripts",
           "// from loader-built scripts: after map rotation the varpool pairs hold the previous load's",
           "// stock addresses (ghost 0x4DECA6). Every stock call must bind locally.",
           ""]
    for script, func, body in bodies:
        out.append("// --- %s::%s ---" % (script, func))
        out.append(body.rstrip("\n"))
        out.append("")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))
    print("emitted %d functions -> %s (%d KB)" % (len(bodies), OUT, os.path.getsize(OUT) // 1024))
    if missing:
        print("MISSING from stock sources (%d, no stub emitted):" % len(missing))
        for s, f2 in sorted(set(missing))[:40]: print("   %s :: %s" % (s, f2))
    if ambiguous:
        print("AMBIGUOUS resolutions (%d):" % len(ambiguous))
        for a in sorted(set(ambiguous))[:25]: print("   name %s -> took %s" % a)
    return 0

if __name__ == "__main__":
    sys.exit(main())
