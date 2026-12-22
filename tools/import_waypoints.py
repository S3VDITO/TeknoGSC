#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
import_waypoints.py - bring ineedbots' IW5 Bot Warfare waypoint files into this repo.

Upstream (https://github.com/ineedbots/iw5_bot_warfare) keeps one waypoint file per map at
scripts/mp/<map>/wps_<file>.gsc: an entry function that assigns an array of spawnstruct()s to
level.waypoints - one struct per waypoint with origin / type / children[], some also with
angles, jav_point or childCount. This tool copies those files for every installed map into

    examples/bots/<map>/wps_<file>.gsc                    source of truth (tracked in git)
    dist/custom_scripts/maps/mp/<map>/wps_<file>.gsc      byte-identical copy the game loads

and regenerates the dispatcher examples/bots/bots_waypoints.gsc (+ dist copy) that maps
getdvar("mapname") to one of them through a static if/else chain of fully qualified calls.

What changes vs upstream: the data lines are copied byte for byte, only the entry is rewritten.
"main" is an engine token on TeknoMW3 (gsc-tool encodes a token name as a numeric slot and the
engine resolves that slot to the stock function), so it becomes load_waypoints(). gsc-tool
lowercases every identifier before that lookup and lets a builtin beat a script function of the
same name, so each function name is checked - case-insensitively - against gsc-tool's IW5 token,
builtin-function and builtin-method tables in third_party/gsc-tool; a colliding name gets a
"wps_" prefix. Every statement in a file must match the known waypoint grammar; anything else
(a call, an expression) stops the import.

Installed maps are read from the fastfiles under <game>/zone/<lang>/mp_*.ff (MW3 keeps them
there; main/*.iwd only hold images and sound and are scanned just as a fallback). Without a game
directory the known stock + DLC list is used and reported as unverified.

Usage (Python 3.8+, standard library only):
    python tools/import_waypoints.py                 # shallow-clone upstream, regenerate both trees
    python tools/import_waypoints.py --upstream DIR  # reuse an existing clone (no network needed)
    python tools/import_waypoints.py --check         # exit 1 if the files on disk are not current
    python tools/import_waypoints.py --compile       # also compile everything with tools/gsc-tool.exe
                                                      # and verify no name became a stock token slot
    python tools/import_waypoints.py --all           # every upstream file, not only installed maps
    python tools/import_waypoints.py --maps mp_dome,mp_alpha
    python tools/import_waypoints.py --list          # only print the map table, write nothing

Exit codes: 0 ok, 1 files not current (--check), 2 bad input / unknown statement, 3 compile failed.
"""
from __future__ import annotations

import argparse
import glob
import os
import re
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import zipfile
import zlib

UPSTREAM_URL = "https://github.com/ineedbots/iw5_bot_warfare"
REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GSC_ENGINE_DIR = os.path.join(REPO_ROOT, "third_party", "gsc-tool", "src", "gsc", "engine")
GSC_TOOL = os.path.join(REPO_ROOT, "tools", "gsc-tool.exe")
DEFAULT_GAME_DIR = os.environ.get("TEKNO_MW3_DIR", r"C:\Games\Call of Duty - Modern Warfare 3")

DISPATCHER = "bots_waypoints"
ENTRY = "load_waypoints"
COLLISION_PREFIX = "wps_"
DISPATCHER_FUNCS = ("bots_waypoints_load", "bots_waypoints_validate", "bots_waypoints_isorigin",
                    "bots_waypoints_report")

# MW3 multiplayer maps. Only used when no game directory can be scanned (then marked UNVERIFIED).
MW3_STOCK = (
    "mp_alpha", "mp_bootleg", "mp_bravo", "mp_carbon", "mp_dome", "mp_exchange", "mp_hardhat",
    "mp_interchange", "mp_lambeth", "mp_mogadishu", "mp_paris", "mp_plaza2", "mp_radar",
    "mp_seatown", "mp_underground", "mp_village",
)
MW3_DLC = (
    "mp_aground_ss", "mp_boardwalk", "mp_burn_ss", "mp_cement", "mp_courtyard_ss", "mp_crosswalk_ss",
    "mp_hillside_ss", "mp_italy", "mp_meteora", "mp_moab", "mp_morningwood", "mp_nola",
    "mp_overwatch", "mp_park", "mp_qadeem", "mp_restrepo_ss", "mp_roughneck", "mp_shipbreaker",
    "mp_six_ss", "mp_terminal_cls", "mp_favela",
)

# Words the lexer turns into keywords (after lowercasing) - never usable as a function name.
GSC_KEYWORDS = frozenset((
    "if", "else", "while", "for", "do", "switch", "case", "default", "break", "continue", "return",
    "wait", "waittill", "waittillmatchstr", "thread", "endon", "notify", "true", "false", "undefined",
    "self", "game", "level", "anim", "include", "define", "inline", "assert", "assertex", "isdefined",
))

# --- waypoint file grammar (output of Bot Warfare's waypoint editor) --------------------------
STAMP = re.compile(rb"^/\*\s*\d+:\d{2}\s*\*/")
IDENT = rb"([A-Za-z_][A-Za-z0-9_]*)"
NUM = rb"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?"
VEC = rb"\(\s*%s\s*,\s*%s\s*,\s*%s\s*\)" % (NUM, NUM, NUM)
FUNC_LINE = re.compile(rb"^%s\s*\(\s*\)\s*$" % IDENT)
ENTRY_STMT = re.compile(rb"^level\.waypoints\s*=\s*(%s)\s*\(\s*\)\s*;$" % IDENT)
EMPTY_ARRAY = re.compile(rb"^waypoints\s*=\s*\[\s*\]\s*;$")
RETURN = re.compile(rb"^return\s+waypoints\s*;$")
STRUCT = re.compile(rb"^waypoints\[(\d+)\]\s*=\s*spawnstruct\s*\(\s*\)\s*;$")
CHILD = re.compile(rb"^waypoints\[(\d+)\]\.children\[(\d+)\]\s*=\s*(\d+)\s*;$")
FIELD = re.compile(rb"^waypoints\[(\d+)\]\.([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*;$")
LITERAL_STR = re.compile(rb'^"[^"\x00]*"$')
LITERAL_NUM = re.compile(rb"^%s$" % NUM)
LITERAL_VEC = re.compile(rb"^%s$" % VEC)
KNOWN_FIELDS = {           # value shape of every field the editor writes
    "origin": LITERAL_VEC,      # ( x, y, z )
    "type": LITERAL_STR,        # stand | crouch | prone | climb | claymore | grenade | javelin | tube
    "angles": LITERAL_VEC,      # ( pitch, yaw, roll ) on crouch / claymore / grenade nodes
    "jav_point": LITERAL_VEC,   # javelin aim point
    "childCount": LITERAL_NUM,  # newer editor builds also store len(children)
}


class ImportError_(Exception):
    """Bad input or an unknown statement - nothing is written."""


class CompileError_(Exception):
    """gsc-tool failed, or a function name came out as a stock token slot."""


def rmtree(path):
    """shutil.rmtree that also clears git's read-only object files on Windows."""
    if not os.path.isdir(path):
        return

    def force(func, target, _exc):
        try:
            os.chmod(target, stat.S_IWRITE)
        except OSError:
            pass
        func(target)

    # Python 3.12 renamed the callback from onerror (exc_info tuple) to onexc (exception)
    shutil.rmtree(path, **({"onexc": force} if sys.version_info >= (3, 12) else {"onerror": force}))


# --- upstream ----------------------------------------------------------------------------------
def obtain_upstream(upstream_dir, no_fetch, quiet):
    """-> (checkout dir, created_by_us). Clones when no checkout is given."""
    if upstream_dir:
        if not os.path.isdir(os.path.join(upstream_dir, "scripts", "mp")):
            raise ImportError_("--upstream %s has no scripts/mp directory" % upstream_dir)
        return os.path.abspath(upstream_dir), False
    if no_fetch:
        raise ImportError_("--no-fetch needs --upstream DIR")
    clone = os.path.join(tempfile.mkdtemp(prefix="iw5_bot_warfare_"), "repo")
    if not quiet:
        print("cloning %s (depth 1) -> %s" % (UPSTREAM_URL, clone))
    try:
        subprocess.run(["git", "clone", "--quiet", "--depth", "1", UPSTREAM_URL, clone],
                       check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except (OSError, subprocess.CalledProcessError) as exc:
        detail = (getattr(exc, "stderr", b"") or b"").decode("utf-8", "replace").strip()
        raise ImportError_("git clone failed (%s) %s - use --upstream DIR with an existing clone" % (exc, detail))
    return clone, True


def upstream_commit(upstream):
    try:
        out = subprocess.run(["git", "rev-parse", "--short=7", "HEAD"], cwd=upstream, check=True,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        return out.stdout.decode("ascii", "replace").strip() or "unknown"
    except (OSError, subprocess.CalledProcessError):
        return "unknown"


def inventory_upstream(upstream):
    """{map: path} for every scripts/mp/<map>/wps_*.gsc."""
    found = {}
    for path in sorted(glob.glob(os.path.join(upstream, "scripts", "mp", "mp_*", "wps_*.gsc"))):
        mapname = os.path.basename(os.path.dirname(path))
        if mapname in found:
            raise ImportError_("%s has two waypoint files (%s, %s)" % (mapname, found[mapname], path))
        found[mapname] = path
    if not found:
        raise ImportError_("no scripts/mp/mp_*/wps_*.gsc under %s" % upstream)
    return found


# --- installed maps ----------------------------------------------------------------------------
FF_ENTRY = re.compile(r"^maps/mp/(mp_[a-z0-9_]+?)(?:_load)?\.(?:ff|d3dbsp)$", re.I)


def detect_installed_maps(game_dir):
    """-> ({map: where}, verified, notes): zone/<lang>/mp_*.ff first, main/*.iwd as a fallback."""
    notes = []
    maps = {}
    zone = os.path.join(game_dir, "zone")
    for path in sorted(glob.glob(os.path.join(zone, "*", "mp_*.ff"))):
        name = os.path.basename(path)[:-3]
        if name.endswith("_load"):
            continue
        maps.setdefault(name, "zone" + os.sep + os.path.basename(os.path.dirname(path)))
    if maps:
        notes.append("map list verified from the fastfiles under %s (main/*.iwd hold images/sound only, "
                     "MW3 keeps MP fastfiles in zone/)" % zone)
        return maps, True, notes

    iwds = sorted(glob.glob(os.path.join(game_dir, "main", "*.iwd"))
                  + glob.glob(os.path.join(game_dir, "main", "main", "*.iwd")))
    for iwd in iwds:
        try:
            with zipfile.ZipFile(iwd) as zf:
                for entry in zf.namelist():
                    m = FF_ENTRY.match(entry)
                    if m:
                        maps.setdefault(m.group(1).lower(), "iwd:" + os.path.basename(iwd))
        except (OSError, zipfile.BadZipFile) as exc:
            notes.append("skipped %s (%s)" % (iwd, exc))
    if maps:
        notes.append("map list verified from the fastfile entries of %d iwd archives under %s"
                     % (len(iwds), os.path.join(game_dir, "main")))
        return maps, True, notes
    notes.append("no mp_*.ff under %s and none inside its iwd archives" % game_dir)
    return {}, False, notes


def select_maps(args, upstream):
    """-> (selected {map: path}, skipped [(map, reason)], installed {map: where}, verified, notes)."""
    installed, verified, notes = {}, False, []
    if args.all or args.maps:
        notes.append("selection by --%s: the installed map list was not used" % ("all" if args.all else "maps"))
        if args.maps:
            wanted = [m.strip().lower() for m in args.maps.split(",") if m.strip()]
            missing = [m for m in wanted if m not in upstream]
            if missing:
                raise ImportError_("no upstream waypoint file for: %s (upstream has %s)"
                                   % (", ".join(missing), ", ".join(sorted(upstream))))
            selected = {m: upstream[m] for m in wanted}
        else:
            selected = dict(upstream)
        skipped = [(m, "not selected") for m in sorted(upstream) if m not in selected]
        return selected, skipped, installed, verified, notes

    if args.game and os.path.isdir(args.game):
        installed, verified, notes = detect_installed_maps(args.game)
    else:
        notes.append("game directory %s not found" % (args.game or "<none>"))
    if not installed:
        installed = {m: "stock list" for m in MW3_STOCK}
        installed.update({m: "DLC list" for m in MW3_DLC})
        notes.append("falling back to the known stock+DLC list - UNVERIFIED")
    selected = {}
    skipped = []
    for mapname in sorted(upstream):
        if mapname in installed:
            selected[mapname] = upstream[mapname]
        else:
            skipped.append((mapname, "not installed here (no fastfile)" if verified else "not an MW3 map"))
    for mapname in sorted(installed):
        if mapname not in upstream:
            skipped.append((mapname, "installed but NO upstream waypoint file"))
    return selected, skipped, installed, verified, notes


# --- reserved names ----------------------------------------------------------------------------
TABLE_ENTRY = re.compile(r'\{\s*(0x[0-9A-Fa-f]+),\s*"((?:[^"\\]|\\.)*)"\s*\}')


def load_reserved():
    """{lowercase name: (kind, id, original)} for gsc-tool tokens, builtins, methods + keywords."""
    tables = (("token", "iw5_pc_token.cpp"), ("builtin", "iw5_pc_func.cpp"), ("method", "iw5_pc_meth.cpp"))
    reserved = {}
    missing = []
    for kind, filename in tables:
        path = os.path.join(GSC_ENGINE_DIR, filename)
        if not os.path.exists(path):
            missing.append(path)
            continue
        with open(path, encoding="utf-8", errors="replace") as fh:
            for ident, name in TABLE_ENTRY.findall(fh.read()):
                # the parser lowercases every NAME before the lookup -> compare lowercased
                reserved.setdefault(name.lower(), (kind, int(ident, 16), name))
    if missing:
        raise ImportError_("gsc-tool name tables not found (they prove a function name is not a stock "
                           "token):\n  " + "\n  ".join(missing))
    for kw in GSC_KEYWORDS:
        reserved.setdefault(kw, ("keyword", 0, kw))
    return reserved


def is_reserved(name, reserved):
    return reserved.get(name.lower())


def safe_name(name, reserved):
    """-> (name to use, collision or None). A colliding name gets the "wps_" prefix."""
    hit = is_reserved(name, reserved)
    if not hit:
        return name, None
    candidate = COLLISION_PREFIX + name
    n = 2
    while is_reserved(candidate, reserved):
        candidate = "%s%s%d" % (COLLISION_PREFIX, name, n)
        n += 1
    return candidate, hit


# --- waypoint file parsing ---------------------------------------------------------------------
class Wps:
    def __init__(self):
        self.map = ""
        self.src = ""
        self.entry = ""          # upstream entry function ("main")
        self.helper = ""         # upstream helper, e.g. "Dome"
        self.helper_out = ""     # after a collision rename
        self.renamed = None      # (kind, id, original) when renamed
        self.lines = []          # data lines, verbatim (EOL stripped)
        self.nodes = set()
        self.types = {}
        self.fields = {}
        self.children = {}       # node -> [(slot, child)]
        self.dangling = 0
        self.gaps = 0
        self.bad_children = 0
        self.childless = 0
        self.isolated = 0
        self.extra_fields = {}


def classify(stmt):
    """-> (kind, match) for one stamp-free statement; anything but plain data raises."""
    for kind, rx in (("empty", EMPTY_ARRAY), ("return", RETURN), ("struct", STRUCT), ("child", CHILD)):
        m = rx.match(stmt)
        if m:
            return kind, m
    m = FIELD.match(stmt)
    if m:
        field, value = m.group(2).decode("ascii"), m.group(3)
        if field in KNOWN_FIELDS:
            if not KNOWN_FIELDS[field].match(value):
                raise ImportError_("bad value for .%s: %s" % (field, stmt.decode("ascii", "replace")))
            return "field", m
        # a field the grammar does not know is passed through only as a plain literal
        if LITERAL_NUM.match(value) or LITERAL_STR.match(value) or LITERAL_VEC.match(value):
            return "extra", m
        raise ImportError_("unknown statement: %s" % stmt.decode("ascii", "replace"))
    raise ImportError_("unknown statement: %s" % stmt.decode("ascii", "replace"))


def parse_wps(mapname, path):
    with open(path, "rb") as fh:
        raw = fh.read()
    if not raw.isascii():
        raise ImportError_("%s: not ASCII" % path)

    w = Wps()
    w.map, w.src = mapname, path
    state = "entry-head"      # entry-head -> entry-brace -> entry-body -> helper-head -> helper-brace -> data -> done
    have_stmt = False
    for lineno, line in enumerate(re.split(rb"\r?\n", raw), 1):
        stripped = line.strip()
        bare = b"" if not stripped or stripped.startswith(b"//") else STAMP.sub(b"", stripped, count=1)
        where = "%s:%d" % (os.path.basename(path), lineno)
        if state == "done":
            if stripped:
                raise ImportError_("%s: trailing content after the last '}': %s" % (where, stripped[:60].decode("ascii", "replace")))
            continue
        if state == "entry-head":
            m = FUNC_LINE.match(stripped)
            if not m:
                if not stripped:
                    continue
                raise ImportError_("%s: expected the entry function header, got %s" % (where, stripped[:60].decode("ascii", "replace")))
            w.entry = m.group(1).decode("ascii")
            state = "entry-brace"
        elif state == "entry-brace":
            if stripped != b"{":
                raise ImportError_("%s: expected '{' after %s()" % (where, w.entry))
            state = "entry-body"
        elif state == "entry-body":
            if stripped == b"}":
                if not have_stmt:
                    raise ImportError_("%s: the entry function never assigns level.waypoints" % path)
                state = "helper-head"
            elif bare:
                m = ENTRY_STMT.match(bare)
                if not m or have_stmt:
                    raise ImportError_("%s: unexpected statement in the entry function: %s" % (where, stripped[:60].decode("ascii", "replace")))
                w.helper = m.group(1).decode("ascii")
                have_stmt = True
        elif state == "helper-head":
            m = FUNC_LINE.match(stripped)
            if not m:
                if not stripped:
                    continue
                raise ImportError_("%s: expected the helper %s(), got %s" % (where, w.helper, stripped[:60].decode("ascii", "replace")))
            if m.group(1).lower() != w.helper.lower().encode("ascii"):
                raise ImportError_("%s: the entry calls %s() but the file defines %s()" % (where, w.helper, m.group(1).decode("ascii")))
            state = "helper-brace"
        elif state == "helper-brace":
            if stripped != b"{":
                raise ImportError_("%s: expected '{' after %s()" % (where, w.helper))
            state = "data"
        elif state == "data":
            if stripped == b"}":
                state = "done"
                continue
            w.lines.append(line)
            if not bare:
                continue   # blank or comment-only line
            kind, m = classify(bare)
            if kind == "struct":
                w.nodes.add(int(m.group(1)))
            elif kind == "child":
                w.children.setdefault(int(m.group(1)), []).append((int(m.group(2)), int(m.group(3))))
            elif kind in ("field", "extra"):
                field = m.group(2).decode("ascii")
                w.fields[field] = w.fields.get(field, 0) + 1
                if field == "type":
                    t = m.group(3).decode("ascii").strip('"')
                    w.types[t] = w.types.get(t, 0) + 1
                if kind == "extra":
                    w.extra_fields[field] = w.extra_fields.get(field, 0) + 1
    if state != "done":
        raise ImportError_("%s: file ends inside the helper function" % path)
    if not w.nodes:
        raise ImportError_("%s: no waypoints" % path)

    # graph consistency (the dispatcher re-checks the same things at run time)
    w.gaps = len(set(range(max(w.nodes) + 1)) - w.nodes)
    for node, links in w.children.items():
        slots = [s for s, _ in links]
        if node not in w.nodes or slots != list(range(len(slots))):
            w.bad_children += 1
        w.dangling += sum(1 for _, c in links if c not in w.nodes)
    inbound = set(c for links in w.children.values() for _, c in links)
    for node in w.nodes:
        if not w.children.get(node):
            w.childless += 1
            if node not in inbound:
                w.isolated += 1
    for need in ("origin", "type"):
        if w.fields.get(need, 0) != len(w.nodes):
            raise ImportError_("%s: %d waypoints but %d .%s lines" % (path, len(w.nodes), w.fields.get(need, 0), need))
    if w.gaps or w.bad_children or w.dangling:
        raise ImportError_("%s: inconsistent graph: %d index gaps, %d bad children arrays, %d dangling links"
                           % (path, w.gaps, w.bad_children, w.dangling))
    return w


def wps_bytes(w, reserved, commit):
    """-> the converted file (bytes). Data lines verbatim, only the entry rewritten."""
    if is_reserved(ENTRY, reserved):
        raise ImportError_("%s: the entry name %s is reserved" % (w.src, ENTRY))
    w.helper_out, w.renamed = safe_name(w.helper, reserved)
    base = os.path.basename(w.src)
    types = " / ".join("%s %d" % kv for kv in sorted(w.types.items(), key=lambda kv: (-kv[1], kv[0])))
    head = [
        "// %s - %d waypoints for %s (Bot Warfare name \"%s\"), as saved by the BW waypoint editor." % (base, len(w.nodes), w.map, w.helper),
        "// Generated by tools/import_waypoints.py from ineedbots/iw5_bot_warfare scripts/mp/%s/%s @ %s" % (w.map, base, commit),
        "// (https://github.com/ineedbots/iw5_bot_warfare - \"feel free to use code ... give credit\").",
        "// The data lines are byte-identical to upstream; only the entry changed: upstream's \"%s\" is an" % w.entry,
        "// engine token on TeknoMW3 (gsc-tool emits a numeric slot, the engine resolves it to the stock",
        "// function), so it is %s() here. Loaded through maps\\mp\\%s::bots_waypoints_load() only." % (ENTRY, DISPATCHER),
        "// Format (read by maps\\mp\\bots_nav.gsc): level.waypoints[i].origin / .type / .children[],",
        "// some nodes also .angles / .jav_point / .childCount. Types: %s." % types,
    ]
    if w.renamed:
        kind, ident, orig = w.renamed
        head.append("// Helper renamed %s -> %s: gsc-tool lowercases names and \"%s\" is a stock %s (0x%X)," % (w.helper, w.helper_out, orig, kind, ident))
        head.append("// the upstream name would be compiled to a numeric slot that the engine resolves to the stock one.")
    if w.extra_fields:
        head.append("// Fields outside the known grammar (plain literals, passed through): %s."
                    % ", ".join(".%s x%d" % kv for kv in sorted(w.extra_fields.items())))
    text = ("\r\n".join(head) + "\r\n\r\n"
            + "%s()\r\n{\r\n\tlevel.waypoints = %s();\r\n}\r\n\r\n" % (ENTRY, w.helper_out)
            + "%s()\r\n{\r\n" % w.helper_out)
    return text.encode("ascii") + b"\r\n".join(w.lines) + b"\r\n}\r\n"


# --- dispatcher ------------------------------------------------------------------------------
VALIDATE_TEXT = (
    "// Runs once after a wps file set level.waypoints. Returns the number of usable waypoints.\r\n"
    "// Repairs, in order (a consistent upstream file passes untouched and is returned as loaded):\r\n"
    "//   1. a waypoint without a 3-component origin is dropped\r\n"
    "//   2. a waypoint without a children array gets an empty one (Bot Warfare's own fix)\r\n"
    "//   3. children entries pointing at a missing or dropped waypoint are removed\r\n"
    "//   4. a waypoint left with no children AND no inbound link (an orphan) is dropped\r\n"
    "//   5. survivors are renumbered into a dense 0..n-1 array: bots_nav indexes level.waypoints\r\n"
    "//      without isdefined guards, a hole would be a script error there\r\n"
    "// Waypoint ids are array indices, so every removal is followed by the renumbering in 5.\r\n"
    "bots_waypoints_validate()\r\n"
    "{\r\n"
    "\tif ( !isdefined( level.waypoints ) || !isdefined( level.waypoints.size ) )\r\n"
    "\t{\r\n"
    "\t\tlevel.waypoints = [];\r\n"
    "\t\tlevel thread bots_waypoints_report( 0, 0, 0, 1 );\r\n"
    "\t\treturn 0;\r\n"
    "\t}\r\n\r\n"
    "\tcount = level.waypoints.size;\r\n"
    "\talive = [];       // alive[i] = 1: waypoint i survives step 1 (sparse by design, read with isdefined)\r\n"
    "\tlinked = [];      // linked[i] = 1: some survivor lists i as a child\r\n"
    "\tdropped = 0;      // waypoints removed (steps 1 and 4)\r\n"
    "\tcut = 0;          // child links removed (step 3)\r\n\r\n"
    "\t// 1 + 2: structure\r\n"
    "\tfor ( i = 0; i < count; i++ )\r\n"
    "\t{\r\n"
    "\t\tif ( !isdefined( level.waypoints[i] ) )\r\n"
    "\t\t{\r\n"
    "\t\t\tdropped++;\r\n"
    "\t\t\tcontinue;\r\n"
    "\t\t}\r\n\r\n"
    "\t\twp = level.waypoints[i];\r\n\r\n"
    "\t\tif ( !bots_waypoints_isorigin( wp ) )\r\n"
    "\t\t{\r\n"
    "\t\t\tdropped++;\r\n"
    "\t\t\tcontinue;\r\n"
    "\t\t}\r\n\r\n"
    "\t\tif ( !isdefined( wp.children ) || !isdefined( wp.children.size ) )\r\n"
    "\t\t{\r\n"
    "\t\t\twp.children = [];\r\n"
    "\t\t}\r\n\r\n"
    "\t\talive[i] = 1;\r\n"
    "\t}\r\n\r\n"
    "\t// 3: links\r\n"
    "\tfor ( i = 0; i < count; i++ )\r\n"
    "\t{\r\n"
    "\t\tif ( !isdefined( alive[i] ) )\r\n"
    "\t\t{\r\n"
    "\t\t\tcontinue;\r\n"
    "\t\t}\r\n\r\n"
    "\t\twp = level.waypoints[i];\r\n\r\n"
    "\t\tif ( !wp.children.size )\r\n"
    "\t\t{\r\n"
    "\t\t\tcontinue;\r\n"
    "\t\t}\r\n\r\n"
    "\t\tclean = [];\r\n\r\n"
    "\t\tfor ( j = 0; j < wp.children.size; j++ )\r\n"
    "\t\t{\r\n"
    "\t\t\tchild = wp.children[j];\r\n\r\n"
    "\t\t\tif ( !isdefined( child ) || child < 0 || child >= count || !isdefined( alive[child] ) )\r\n"
    "\t\t\t{\r\n"
    "\t\t\t\tcut++;\r\n"
    "\t\t\t\tcontinue;\r\n"
    "\t\t\t}\r\n\r\n"
    "\t\t\tclean[clean.size] = child;\r\n"
    "\t\t\tlinked[child] = 1;\r\n"
    "\t\t}\r\n\r\n"
    "\t\twp.children = clean;\r\n"
    "\t}\r\n\r\n"
    "\t// 4: orphans - childless AND unlinked. Childless nodes that others link to (camp spots) stay.\r\n"
    "\tfor ( i = 0; i < count; i++ )\r\n"
    "\t{\r\n"
    "\t\tif ( !isdefined( alive[i] ) || level.waypoints[i].children.size || isdefined( linked[i] ) )\r\n"
    "\t\t{\r\n"
    "\t\t\tcontinue;\r\n"
    "\t\t}\r\n\r\n"
    "\t\talive[i] = undefined;\r\n"
    "\t\tdropped++;\r\n"
    "\t}\r\n\r\n"
    "\tif ( !dropped )\r\n"
    "\t{\r\n"
    "\t\t// nothing removed (links cut in place need no renumbering) - the normal case\r\n"
    "\t\tlevel thread bots_waypoints_report( count, dropped, cut, 1 );\r\n"
    "\t\treturn count;\r\n"
    "\t}\r\n\r\n"
    "\t// 5: renumber into a dense array\r\n"
    "\tremap = [];\r\n"
    "\tkept = [];\r\n\r\n"
    "\tfor ( i = 0; i < count; i++ )\r\n"
    "\t{\r\n"
    "\t\tif ( !isdefined( alive[i] ) )\r\n"
    "\t\t{\r\n"
    "\t\t\tcontinue;\r\n"
    "\t\t}\r\n\r\n"
    "\t\tremap[i] = kept.size;\r\n"
    "\t\tkept[kept.size] = level.waypoints[i];\r\n"
    "\t}\r\n\r\n"
    "\tfor ( i = 0; i < kept.size; i++ )\r\n"
    "\t{\r\n"
    "\t\twp = kept[i];\r\n\r\n"
    "\t\tfor ( j = 0; j < wp.children.size; j++ )\r\n"
    "\t\t{\r\n"
    "\t\t\twp.children[j] = remap[wp.children[j]];\r\n"
    "\t\t}\r\n"
    "\t}\r\n\r\n"
    "\tlevel.waypoints = kept;\r\n"
    "\tlevel thread bots_waypoints_report( kept.size, dropped, cut, 1 );\r\n\r\n"
    "\treturn kept.size;\r\n"
    "}\r\n\r\n"
    "// origin must have three components. GSC cannot ask for a type, so only the three slots are checked.\r\n"
    "bots_waypoints_isorigin( wp )\r\n"
    "{\r\n"
    "\tif ( !isdefined( wp.origin ) )\r\n"
    "\t{\r\n"
    "\t\treturn 0;\r\n"
    "\t}\r\n\r\n"
    "\treturn ( isdefined( wp.origin[0] ) && isdefined( wp.origin[1] ) && isdefined( wp.origin[2] ) );\r\n"
    "}\r\n\r\n"
    "// ONE console line per map load. The printconsole dispatcher is installed a frame after bots_init\r\n"
    "// runs (see bots_init), so it has to come from a thread - the idiom of bots_objective_init.\r\n"
    "bots_waypoints_report( nodes, dropped, cut, known )\r\n"
    "{\r\n"
    "\twait 1;\r\n\r\n"
    "\tmsg = \"waypoints \" + getdvar( \"mapname\" ) + \" \";\r\n\r\n"
    "\tif ( !known )\r\n"
    "\t{\r\n"
    "\t\tmsg = msg + \"none: no waypoint file for this map\";\r\n"
    "\t}\r\n"
    "\telse\r\n"
    "\t{\r\n"
    "\t\tmsg = msg + nodes + \" nodes\";\r\n\r\n"
    "\t\tif ( dropped || cut )\r\n"
    "\t\t{\r\n"
    "\t\t\tmsg = msg + \" (dropped \" + dropped + \", cut \" + cut + \" links)\";\r\n"
    "\t\t}\r\n"
    "\t}\r\n\r\n"
    "\tsetarchive( \"printconsole\", \"BOTS: \" + msg );\r\n"
    "}\r\n"
)


def dispatcher_bytes(entries, skipped, commit, reserved):
    """entries: [(map, filebase, nodes, helper_out)] sorted by map."""
    for name in DISPATCHER_FUNCS + (ENTRY,):
        hit = is_reserved(name, reserved)
        if hit:
            raise ImportError_("dispatcher function %s collides with a stock %s (%s)" % (name, hit[0], hit[2]))
    for e in entries:
        if is_reserved(e[3], reserved):
            raise ImportError_("helper %s of %s is a reserved name" % (e[3], e[0]))
    total = sum(e[2] for e in entries)
    head = [
        "// %s.gsc - waypoint dispatcher: loads the waypoint file that belongs to the current map." % DISPATCHER,
        "// GENERATED by tools/import_waypoints.py from ineedbots/iw5_bot_warfare@%s - do not edit by hand," % commit,
        "// re-run the tool instead (python tools/import_waypoints.py --check tells you whether the files are current).",
        "//",
        "// Bot Warfare keeps one waypoint file per map (maps\\mp\\<map>\\wps_<file>.gsc, entry %s()," % ENTRY,
        "// data: level.waypoints[i].origin / .type / .children[] - see PORT_CONTRACT.md and bots_nav.gsc).",
        "// GSC has no getfunction-by-name and cannot build a script path at run time, so mapname -> file is the",
        "// static if/else chain of fully qualified calls below. The #include lines only let gsc-tool resolve the",
        "// files at compile time: the TeknoGSC loader fetches a script on the first far call into it, so exactly",
        "// ONE wps file is compiled and loaded per map, never all of them.",
        "//",
        "// Entry:   maps\\mp\\%s::bots_waypoints_load()  (from bots_init, once per map load)" % DISPATCHER,
        "//          -> number of usable waypoints. Unknown map: level.waypoints = [] and 0.",
        "//          bots_waypoints_validate() repairs the graph once; ONE console line per map load.",
        "//",
        "// %d maps, %d waypoints:" % (len(entries), total),
        "//    map              file                     nodes",
    ]
    head += ["//    %-16s %-22s %5d" % (e[0], e[1] + ".gsc", e[2]) for e in entries]
    if skipped:
        head.append("//")
        head.append("// Upstream waypoint files NOT wired here:")
        head += ["//    %-16s %s" % (m, r) for m, r in skipped]
    includes = "".join("#include maps\\mp\\%s\\%s;\r\n" % (e[0], e[1]) for e in entries)
    chain = "".join(
        "%sif ( map == \"%s\" )\r\n\t{\r\n\t\tmaps\\mp\\%s\\%s::%s();\r\n\t}\r\n"
        % ("\t" if k == 0 else "\telse ", e[0], e[0], e[1], ENTRY)
        for k, e in enumerate(entries))
    text = (
        "\r\n".join(head) + "\r\n\r\n" + includes + "\r\n"
        + "bots_waypoints_load()\r\n"
        + "{\r\n"
        + "\tlevel.waypoints = [];   // never carry a previous map's graph\r\n"
        + "\tmap = getdvar( \"mapname\" );\r\n\r\n"
        + chain
        + "\telse\r\n"
        + "\t{\r\n"
        + "\t\t// no waypoint file for this map: 0 waypoints, bots.gsc decides what the bots do then\r\n"
        + "\t\tlevel thread bots_waypoints_report( 0, 0, 0, 0 );\r\n"
        + "\t\treturn 0;\r\n"
        + "\t}\r\n\r\n"
        + "\treturn bots_waypoints_validate();\r\n"
        + "}\r\n\r\n"
        + VALIDATE_TEXT
    )
    return text.encode("ascii")


# --- output ----------------------------------------------------------------------------------
def read_bytes(path):
    with open(path, "rb") as fh:
        return fh.read()


def norm_eol(data):
    return data.replace(b"\r\n", b"\n")   # git may check CRLF out as LF or vice versa (core.autocrlf)


def write_both(outputs, args, check_only, quiet):
    """outputs: [(rel to maps/mp, bytes)] -> both trees. Returns a list of drift / stale problems."""
    problems = []
    for label, root in (("examples", args.examples), ("dist", args.dist)):
        wanted = set()
        for rel, data in outputs:
            path = os.path.join(root, rel.replace("/", os.sep))
            wanted.add(os.path.normcase(os.path.abspath(path)))
            if check_only:
                if not os.path.exists(path):
                    problems.append("%s: missing %s" % (label, rel))
                elif norm_eol(read_bytes(path)) != norm_eol(data):
                    problems.append("%s: out of date %s" % (label, rel))
                continue
            if os.path.exists(path) and read_bytes(path) == data:
                continue
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as fh:
                fh.write(data)
            if not quiet:
                print("wrote %s/%s (%d bytes)" % (label, rel, len(data)))
        # waypoint files the generator would no longer produce (map dropped, upstream renamed)
        for path in sorted(glob.glob(os.path.join(root, "mp_*", "wps_*.gsc"))):
            if os.path.normcase(os.path.abspath(path)) in wanted:
                continue
            rel = os.path.relpath(path, root).replace(os.sep, "/")
            if check_only:
                problems.append("%s: stale %s" % (label, rel))
                continue
            os.remove(path)
            if not os.listdir(os.path.dirname(path)):
                os.rmdir(os.path.dirname(path))
            print("removed stale %s/%s" % (label, rel))
    return problems


# --- compile check ----------------------------------------------------------------------------
def read_stack(gscbin):
    """The uncompressed stack of a gsc-tool .gscbin (same layout loader/pack_gsc.py unpacks)."""
    data = read_bytes(gscbin)
    if not data.startswith(b"GSC\0"):
        raise CompileError_("%s: not a gsc-tool .gscbin" % gscbin)
    nl = data.index(b"\0") + 1
    comp_len, stack_len, code_len = struct.unpack("<III", data[nl:nl + 12])
    pos = nl + 12
    stack = zlib.decompress(data[pos:pos + comp_len])
    if len(stack) != stack_len:
        raise CompileError_("%s: stack length mismatch" % gscbin)
    return stack, code_len


def inline(name):
    """A function record / call operand is `u16 0 + "name\0"` when gsc-tool did NOT map the name
    onto a stock token; a token slot is `u16 id` with no inline copy anywhere in the stack."""
    return b"\x00\x00" + name.lower().encode("ascii") + b"\x00"


def compile_and_verify(outputs, quiet):
    """Stage maps/mp/**, compile it with tools/gsc-tool.exe, prove every name is inline."""
    if not os.path.exists(GSC_TOOL):
        raise CompileError_("gsc-tool.exe not found at %s" % GSC_TOOL)
    stage = tempfile.mkdtemp(prefix="wps_stage_")
    try:
        for rel, data in outputs:
            path = os.path.join(stage, "maps", "mp", rel.replace("/", os.sep))
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as fh:
                fh.write(data)
        proc = subprocess.run([GSC_TOOL, "-m", "comp", "-g", "iw5", "-s", "pc", "-w", stage, os.path.join("maps", "mp")],
                              cwd=stage, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        out = proc.stdout.decode("utf-8", "replace")
        if proc.returncode != 0 or "[ERROR]" in out or "error:" in out.lower():
            raise CompileError_("gsc-tool failed (exit %d):\n%s" % (proc.returncode, out.strip()))
        failed = []
        for rel, data in outputs:
            gscbin = os.path.join(stage, "compiled", "iw5", rel.replace("/", os.sep)[:-4] + ".gscbin")
            if not os.path.exists(gscbin):
                failed.append("%s: gsc-tool produced no output" % rel)
                continue
            stack, code_len = read_stack(gscbin)
            code_lines = [ln for ln in data.decode("ascii").splitlines() if not ln.lstrip().startswith("//")]
            code = "\n".join(code_lines)
            funcs = re.findall(r"^([A-Za-z_][A-Za-z0-9_]*)\s*\([^)]*\)\s*$", code, re.M)   # definitions
            bad = [fn for fn in funcs if inline(fn) not in stack]
            for mapname, base in set(re.findall(r"maps\\mp\\(mp_[a-z0-9_]+)\\(wps_[a-z0-9_]+)::%s\(\)" % ENTRY, code)):
                if b"\x00\x00maps/mp/%s/%s\x00" % (mapname.encode(), base.encode()) not in stack:
                    bad.append("script %s/%s" % (mapname, base))
            calls = len(re.findall(r"::%s\(\)" % ENTRY, code))
            if calls and stack.count(inline(ENTRY)) != calls:
                bad.append("%s() far-call operand x%d" % (ENTRY, calls))
            if bad:
                failed.append("%s: stock token slot for %s" % (rel, ", ".join(bad)))
            elif not quiet:
                print("compiled ok  %-34s %d functions, %d code bytes" % (rel, len(funcs), code_len))
        if failed:
            raise CompileError_("a name was emitted as a stock token slot:\n  " + "\n  ".join(failed))
    finally:
        rmtree(stage)


# --- main -------------------------------------------------------------------------------------
def print_table(entries, skipped, installed, verified, notes):
    print("%-16s %-22s %6s  %-16s %s" % ("map", "file", "nodes", "helper", "where"))
    for e in entries:
        print("%-16s %-22s %6d  %-16s %s" % (e[0], e[1] + ".gsc", e[2], e[4], installed.get(e[0], "--")))
    print("%d maps, %d waypoints (%s)" % (
        len(entries), sum(e[2] for e in entries),
        "installed maps verified on this machine" if verified else "map list UNVERIFIED"))
    for note in notes:
        print("note: " + note)
    if skipped:
        print("skipped:")
        for mapname, reason in skipped:
            print("  %-16s %s" % (mapname, reason))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--upstream", metavar="DIR", help="existing iw5_bot_warfare checkout (default: shallow clone into a temp dir)")
    ap.add_argument("--no-fetch", action="store_true", help="never clone; requires --upstream")
    ap.add_argument("--game", metavar="DIR", default=DEFAULT_GAME_DIR,
                    help="MW3 game root for the installed map list (default %(default)s, env TEKNO_MW3_DIR)")
    ap.add_argument("--all", action="store_true", help="import every upstream waypoint file, not only the installed maps")
    ap.add_argument("--maps", metavar="LIST", help="comma separated map names to import (e.g. mp_dome,mp_alpha)")
    ap.add_argument("--examples", metavar="DIR", default=os.path.join(REPO_ROOT, "examples", "bots"),
                    help="source tree, laid out as maps/mp (default %(default)s)")
    ap.add_argument("--dist", metavar="DIR", default=os.path.join(REPO_ROOT, "dist", "custom_scripts", "maps", "mp"),
                    help="the tree the game loads (default %(default)s)")
    ap.add_argument("--check", action="store_true",
                    help="write nothing; exit 1 if the files on disk differ from what would be generated")
    ap.add_argument("--compile", action="store_true",
                    help="also compile every generated file with tools/gsc-tool.exe and verify no token slots")
    ap.add_argument("--list", action="store_true", help="only print the map table")
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args(argv)

    upstream_dir = None
    try:
        reserved = load_reserved()
        upstream_dir, ours = obtain_upstream(args.upstream, args.no_fetch, args.quiet)
        try:
            upstream = inventory_upstream(upstream_dir)
            commit = upstream_commit(upstream_dir)
            selected, skipped, installed, verified, notes = select_maps(args, upstream)

            outputs = []   # (path relative to maps/mp, bytes)
            entries = []   # (map, filebase, nodes, helper_out, helper shown)
            for mapname in sorted(selected):
                w = parse_wps(mapname, selected[mapname])
                base = os.path.basename(w.src)[:-4]
                outputs.append(("%s/%s.gsc" % (mapname, base), wps_bytes(w, reserved, commit)))
                entries.append((mapname, base, len(w.nodes), w.helper_out,
                                w.helper if not w.renamed else "%s->%s" % (w.helper, w.helper_out)))
            if not entries:
                raise ImportError_("nothing selected")
            outputs.append((DISPATCHER + ".gsc", dispatcher_bytes(entries, skipped, commit, reserved)))

            if not args.quiet or args.list:
                print("upstream %s @ %s: %d waypoint files, %d selected" % (UPSTREAM_URL, commit, len(upstream), len(entries)))
                print_table(entries, skipped, installed, verified, notes)
            if args.list:
                return 0
            if args.compile:
                compile_and_verify(outputs, args.quiet)
            problems = write_both(outputs, args, check_only=args.check, quiet=args.quiet)
            if problems:
                print("NOT CURRENT (%d):" % len(problems))
                for p in problems:
                    print("  " + p)
                return 1
            if not args.quiet:
                print("%s: %d files per tree are %s" % ("check" if args.check else "done", len(outputs),
                                                        "current" if args.check else "written"))
            return 0
        finally:
            if ours:
                rmtree(os.path.dirname(upstream_dir))
    except ImportError_ as exc:
        print("ERROR: %s" % exc, file=sys.stderr)
        return 2
    except CompileError_ as exc:
        print("COMPILE ERROR: %s" % exc, file=sys.stderr)
        return 3


if __name__ == "__main__":
    sys.exit(main())
