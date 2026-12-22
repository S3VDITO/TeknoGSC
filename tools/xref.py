#!/usr/bin/env python3
"""xref.py - offline xref finder for iw5mp_server.exe (no rizin project needed).

    python tools/xref.py <addr> [<addr> ...]        callers (E8 rel32 / JMP rel32) + absolute refs
    python tools/xref.py --range <lo> <hi>          every call target in [lo, hi) with a histogram

Addresses are image-relative (image base 0x400000, no relocation in this exe).  Only the code
section is scanned for E8/E9; absolute dwords are searched in the whole image.
"""
import struct
import sys

EXE = r"C:/Games/Call of Duty - Modern Warfare 3/iw5mp_server.exe"
BASE = 0x400000


def sections(data):
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    nsec = struct.unpack_from("<H", data, pe + 6)[0]
    optsz = struct.unpack_from("<H", data, pe + 20)[0]
    sec = pe + 24 + optsz
    out = []
    for i in range(nsec):
        name = data[sec:sec + 8].rstrip(b"\0").decode(errors="replace")
        vsize, va, rsize, raw = struct.unpack_from("<IIII", data, sec + 8)
        out.append((name, BASE + va, vsize, raw, rsize))
        sec += 40
    return out


def main():
    args = sys.argv[1:]
    if not args:
        sys.exit(__doc__)
    data = open(EXE, "rb").read()
    secs = sections(data)
    text = [s for s in secs if s[0].startswith(".text")][0]
    tva, tsize, traw, trsz = text[1], text[2], text[3], text[4]
    code = data[traw:traw + tsize]
    if args[0] == "--range":
        lo, hi = int(args[1], 0), int(args[2], 0)
        hist = {}
        for i in range(len(code) - 5):
            if code[i] in (0xE8, 0xE9):
                t = tva + i + 5 + struct.unpack_from("<i", code, i + 1)[0]
                if lo <= t < hi:
                    hist[t] = hist.get(t, 0) + 1
        for t, n in sorted(hist.items(), key=lambda kv: -kv[1]):
            print("%4d  0x%08x" % (n, t))
        return
    for a in args:
        addr = int(a, 0)
        print("== xrefs to 0x%08x" % addr)
        for i in range(len(code) - 5):
            op = code[i]
            if op in (0xE8, 0xE9):
                t = tva + i + 5 + struct.unpack_from("<i", code, i + 1)[0]
                if t == addr:
                    print("  %s 0x%08x" % ("call" if op == 0xE8 else "jmp ", tva + i))
        needle = struct.pack("<I", addr)
        start = 0
        while True:
            j = data.find(needle, start)
            if j < 0:
                break
            # map file offset -> va
            for name, va, vsize, raw, rsize in secs:
                if raw <= j < raw + rsize:
                    print("  abs  0x%08x (%s)" % (va + (j - raw), name))
                    break
            start = j + 1


if __name__ == "__main__":
    main()
