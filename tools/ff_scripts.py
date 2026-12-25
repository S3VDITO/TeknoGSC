# ff_scripts.py - universal IW5 (TeknoMW3) fastfile script extractor/decompiler.
#
# FF container layouts (verified on Steam/Tekno MW3 zone files):
#   IWffu100 (unsigned, e.g. common.ff): one zlib stream at file offset 0x15.
#   IWff0100 + "IWffs100" @0x15 (signed, all MP/patch FFs): 9-byte preamble @0x0C,
#     then chunks of 0x2000 from 0x2015: groups of 257 = chunk 0 is the auth/hash
#     table (skip), chunks 1..256 concatenate into ONE zlib stream (data starts 0x4015).
#
# Zone script-asset layout (rawfile type 0x27 = engine SptHeader, matches loader/hook_core.h):
#   [u32 SL-name-id or -1][u32 compLen][u32 stackLen][u32 codeLen][-1][-1]
#   [name\0  (only when SL-id == -1)]  [zlib: stack, stackLen bytes]  [raw bytecode, codeLen bytes]
#
# gscbin for gsc-tool: [name\0][u32 compLen][u32 stackLen][u32 codeLen][zlib stack][raw bytecode]
#
# Usage:
#   python tools/ff_scripts.py <file.ff> [outdir]     # extract zone + all scripts + decompile
import sys, os, zlib, struct, subprocess

CHUNK = 0x2000
GROUP = 257
GSC_TOOL = os.path.join(os.path.dirname(__file__), "gsc-tool.exe")

def zone_from_ff(path):
    raw = open(path, "rb").read()
    magic = raw[:8]
    if magic == b"IWffu100":
        return zlib.decompressobj().decompress(raw[0x15:])
    if magic == b"IWff0100":
        parts = []
        n = len(raw)
        off = 0x2015
        while off + CHUNK <= n:
            g = (off - 0x2015) // CHUNK
            if g % GROUP != 0:
                parts.append(raw[off:off + CHUNK])
            off += CHUNK
        d = zlib.decompressobj()
        out = d.decompress(b"".join(parts))
        if not d.eof:
            print("WARN: %s: zlib stream incomplete (eof=0), tail lost" % os.path.basename(path))
        return out
    raise SystemExit("unknown FF magic: %r" % magic)

def is_zlib(data, off):
    return data[off] == 0x78 and (data[off] * 256 + data[off + 1]) % 31 == 0

def walk_scripts(zone, tag, outdir):
    n = len(zone)
    found = 0
    i = zone.find(b"\x78")
    while i != -1 and i < n - 2:
        if not is_zlib(zone, i):
            i = zone.find(b"\x78", i + 1)
            continue
        d = zlib.decompressobj()
        try:
            window = zone[i:i + (8 << 20)]
            stack = d.decompress(window)  # bounded window: fast, streams are small
        except Exception:
            i = zone.find(b"\x78", i + 1)
            continue
        used = len(window) - len(d.unused_data)
        if used <= 0 or not d.eof:
            i = zone.find(b"\x78", i + 1)
            continue
        # script asset layouts (both end with ff*8 before the name/zlib):
        #   named  : [csize][usize][codelen][-1][-1][name\0][zlib] [raw code]
        #   unnamed: [SL-id][csize][usize][codelen][-1][-1][zlib]  [raw code]
        ok = False
        if i >= 32:
            name = None
            j = i - 1  # name's NUL sits at i-1
            m = j
            while m > 0 and 32 <= zone[m - 1] < 127:
                m -= 1
            nm = zone[m:j]
            if 3 <= len(nm) <= 64 and zone[j - 8:j] == b"\xff" * 8:
                csize, usize, codelen = struct.unpack_from("<III", zone, j - 20)
                if csize == used and usize == len(stack):
                    name = nm.decode("ascii", "replace")
            if name is None and zone[i - 8:i] == b"\xff" * 8:
                csize, usize, codelen = struct.unpack_from("<III", zone, i - 20)
                slid = struct.unpack_from("<I", zone, i - 24)[0]
                if csize == used and usize == len(stack) and slid != 0xFFFFFFFF:
                    name = "sl_%08X" % slid
            if name is not None:
                bytecode = zone[i + used: i + used + codelen] if codelen else b""
                if codelen and len(bytecode) != codelen:
                    bytecode = b""
                    codelen = 0
                write_script(outdir, tag, name, stack, csize, usize, codelen, bytecode, i)
                found += 1
                ok = True
        i = zone.find(b"\x78", i + (used if ok else 1))
    return found

def write_script(outdir, tag, name, stack, csize, usize, codelen, bytecode, off):
    safe = name.replace("/", "__").replace("\\", "__")
    d = os.path.join(outdir, tag)
    os.makedirs(d, exist_ok=True)
    gsb = os.path.join(d, safe + ".gscbin")
    nm = name.encode("ascii", "replace") + b"\x00"
    open(gsb, "wb").write(nm + struct.pack("<III", csize, usize, codelen) +
                          zlib.compress(stack, 9) + bytecode)
    print("  %-44s stack %6d  code %6d  @0x%x" % (name, usize, codelen, off))

def main():
    path = sys.argv[1]
    outdir = sys.argv[2] if len(sys.argv) > 2 else "tmp/ff_scripts"
    base = os.path.splitext(os.path.basename(path))[0]
    os.makedirs(outdir, exist_ok=True)
    print("[%s] decompressing zone..." % base)
    zone = zone_from_ff(path)
    zone_path = os.path.join(outdir, base + ".zone")
    open(zone_path, "wb").write(zone)
    print("[%s] zone %d bytes -> %s" % (base, len(zone), zone_path))
    print("[%s] scanning script assets..." % base)
    cnt = walk_scripts(zone, base, outdir)
    print("[%s] %d script assets" % (base, cnt))
    # decompile all
    for root, _, files in os.walk(outdir):
        for f in sorted(files):
            if f.endswith(".gscbin"):
                gsb = os.path.join(root, f)
                r = subprocess.run([GSC_TOOL, "-m", "decomp", "-g", "iw5", "-s", "pc", gsb],
                                   capture_output=True, text=True)
                line = (r.stdout + r.stderr).strip().splitlines()
                status = line[-1] if line else "?"
                print("  decomp %-50s %s" % (os.path.relpath(gsb, outdir), status))

if __name__ == "__main__":
    main()
