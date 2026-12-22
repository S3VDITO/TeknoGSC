#!/usr/bin/env python3
"""parse_rizin.py - offline helper for rizin disassembly dumps (no rizin needed at run time).

Feed it the output of e.g.
    rizin -q -e scr.color=0 -e asm.lines=false -e asm.bytes=true -c "s 0x41b000; pD 0xc000" iw5mp_server.exe > dump.txt

Sub-commands
  functions DUMP [--min-size 0x400]
        List function starts (first instruction after an int3 padding run) with their size and
        instruction count. The big one in the bg_ region is PM_Weapon.
  masks DUMP --offset N --masks 0x1,0x2,... [--prev 1] [--base 0x41b000]
        Find every instruction that tests / ands / ors / cmps a memory operand at +offset
        (e.g. [ebx+0x08] = pmove_t.cmd.buttons when cmd is embedded at pm+4) or a bare register
        (test eax, imm) with one of the given immediates. --prev 1 also prints the preceding
        instruction so `mov eax, [esi+8]; test eax, 0x10000` pairs are visible.
  calls DUMP --from 0x421540 --to 0x421e60
        Histogram of call targets inside an address range.

Every hit prints `address | instruction` so the result can be pasted straight into a comment.
"""
import argparse
import re
import sys

LINE = re.compile(r'^(0x[0-9a-fA-F]{8})\s+(?:[0-9a-f.]{2,24}\s+)?([a-z0-9.]{2,10})\s*(.*?)\s*(?:;.*)?$')


def load(path):
    rows = []
    with open(path, encoding='utf-8', errors='replace') as f:
        for line in f:
            m = LINE.match(line.rstrip('\n'))
            if not m:
                continue
            addr, mnem, ops = m.groups()
            ops = re.sub(r'\s+', ' ', ops)
            rows.append((int(addr, 16), mnem, ops))
    return rows


def functions(rows, min_size):
    starts, prev_int3 = [], False
    for i, (_a, mnem, _o) in enumerate(rows):
        if prev_int3 and mnem != 'int3':
            starts.append(i)
        prev_int3 = mnem == 'int3'
    starts.append(len(rows))
    for k in range(len(starts) - 1):
        i, j = starts[k], starts[k + 1]
        a = rows[i][0]
        end = rows[j][0] if j < len(rows) else rows[-1][0] + 1
        size = end - a
        if size >= min_size:
            print('0x%08x  size 0x%05x  insns %5d' % (a, size, j - i))


def masks(rows, offset, mask_list, prev):
    mem = re.compile(r'\[(e[a-z]{2})\+0x0*%x\]' % offset)
    imm_re = re.compile(r'0x([0-9a-fA-F]+)$')
    for idx, (a, mnem, ops) in enumerate(rows):
        if mnem not in ('test', 'and', 'or', 'cmp', 'test.'):
            continue
        if not mem.search(ops) and not re.match(r'^(e[a-z]{2}),\s', ops):
            continue
        m = imm_re.search(ops)
        if not m:
            continue
        try:
            imm = int(m.group(1), 16)
        except ValueError:
            continue
        if imm not in mask_list:
            continue
        for k in range(max(0, idx - prev), idx):
            print('        %s  %s %s' % ('0x%08x' % rows[k][0], rows[k][1], rows[k][2]))
        print('HIT  0x%08x  %s %s' % (a, mnem, ops))


def calls(rows, lo, hi):
    hist = {}
    for a, mnem, ops in rows:
        if lo <= a < hi and mnem == 'call':
            hist[ops] = hist.get(ops, 0) + 1
    for t, n in sorted(hist.items(), key=lambda kv: -kv[1]):
        print('%4d  %s' % (n, t))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    p = sub.add_parser('functions')
    p.add_argument('dump')
    p.add_argument('--min-size', default='0x400')
    p = sub.add_parser('masks')
    p.add_argument('dump')
    p.add_argument('--offset', type=lambda s: int(s, 0), default=0x8)
    p.add_argument('--masks', required=True)
    p.add_argument('--prev', type=int, default=0)
    p = sub.add_parser('calls')
    p.add_argument('dump')
    p.add_argument('--from', dest='lo', type=lambda s: int(s, 0), required=True)
    p.add_argument('--to', dest='hi', type=lambda s: int(s, 0), required=True)
    a = ap.parse_args()
    rows = load(a.dump)
    if not rows:
        sys.exit('no instructions parsed from %s' % a.dump)
    if a.cmd == 'functions':
        functions(rows, int(a.min_size, 0))
    elif a.cmd == 'masks':
        ml = {int(x, 0) for x in a.masks.split(',') if x}
        masks(rows, a.offset, ml, a.prev)
    else:
        calls(rows, a.lo, a.hi)


if __name__ == '__main__':
    main()
