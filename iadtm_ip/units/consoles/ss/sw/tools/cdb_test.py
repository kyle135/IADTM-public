#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Check the Saturn CD block's logic, cdblock/cdb.c (Saturn Gate 10 step 3).

usage: cdb_test.py HOST [--runs N] [--steps N] [--seed N] [--jobs N]

HOST is cdblock/cdb_host.c compiled. Two kinds of runs, both sent to the C and to the model
(cdb_ref.py), whose answers and whole visible state must be the same after every command:
  - cases by hand, with what ST-38-R1 and ST-162 say must come out
  - random command sequences
Each is done twice: with the C's functions called, and with the host's commands in CR1-CR4
(cdblock/cdb_cr.h), packed here from doc/SS_CD_COMMANDS.md.
"""
import argparse, collections, concurrent.futures, os, random, subprocess, sys
import cdb_ref as R
from cdb_ref import *

# ==== Discs ======================================================================================
def rec(name, fad, size, flags=0, xar=0, unit=0, gap=0, xa=None):
    """A directory record (ECMA-119 9.1), with CD-ROM XA's system use: xa = (attributes' high byte, file number)"""
    lba = max(fad - 150 - xar, 0)
    r = bytes((0, xar)) + lba.to_bytes(4, 'little') + lba.to_bytes(4, 'big') + size.to_bytes(4, 'little') + size.to_bytes(4, 'big')
    r += bytes(7) + bytes((flags, unit, gap, 1, 0, 0, 1, len(name))) + name + bytes((len(name) + 1) % 2)
    if xa: r += bytes((0, 0, 0, 0, xa[0], 0x55)) + b'XA' + bytes((xa[1], 0, 0, 0, 0, 0))
    r += bytes(len(r) % 2)
    return bytes((len(r),)) + r[1:]

def use(b):                                     # Something else in the system use
    r = rec(b'USE.BIN;1', 700, 1)
    return bytes((len(r) + len(b),)) + r[1:] + b

def directory(at, sectors, up, files):
    """{FAD: bytes}; its size is all its sectors'"""
    out, now = {}, b''
    for r in [rec(b'\0', at, 2048 * sectors, 2), rec(b'\1', *up, 2), *files]:
        if len(now) + len(r) > 2048: out[at + len(out)] = now.ljust(2048, b'\0'); now = b''
        now += r
    out[at + len(out)] = now.ljust(2048, b'\0')
    assert len(out) <= sectors
    return out

def volume(root, size, ident=b'\1CD001\1\0'):
    return {166: (ident.ljust(156, b'\0') + rec(b'\0', root, size, 2)).ljust(2048, b'\0')}

def many(n): return [rec(b'%c' % (65 + i % 26), 300 + i, 100 * i) for i in range(n)]

SATURN = b'SEGA SEGASATURN '
BIG = {150: (SATURN + b'SEGA TP T-1  ').ljust(2048, b' '), **volume(170, 4096), **directory(170, 2, (170, 4096), [
    rec(b'EMPTY.BIN;1', 400, 0), rec(b'ONE.BIN;1', 400, 1), rec(b'TWO.BIN;1', 404, 2049),           # fid 2-4
    rec(b'INTER.XA;1', 410, 10 * 2048, unit=2, gap=1, xa=(0x38, 1)),                                # 5: every 4th sector is its
    rec(b'XAR.BIN;1', 430, 3 * 2048, xar=2), rec(b'FORM2.XA;1', 440, 7 * 2048, xa=(0x10, 2)),       # 6, 7
    rec(b'MANY', 175, 20480, 2), rec(b'FULL', 190, 5 * 2048, 2), rec(b'NOTHING', 200, 0, 2),        # 8-10
    rec(b'RUBBISH', 198, 2048, 2), rec(b'FAR', 5000, 2048, 2), rec(b'ALONE', 199, 2048, 2),         # 11-13
    rec(b'XADIR', 172, 2048, 0, xa=(0x88, 0)), rec(b'NOTDIR', 172, 2048, 2, xa=(0x08, 0)),          # 14, 15
    rec(b'PAST.BIN;1', 790, 100000), rec(b'GONE.BIN;1', 9000, 5000), rec(b'HUGE.BIN;1', 500, 0xFFFFFFFF),  # 16-18
    *(rec(b'LONGNAME%02d.TXT;1' % i, 600 + i, 2000 * i) for i in range(40)),
    rec(b'CROSS', 174, 2048, 2), use(b'\0\0\0\0\x88\x55XB\1\0\0\0\0\0'), use(b'\0\0\0\0\x88\x55XA\1\0')]),                                                                  # 59: its last record crosses the sector's end
    174: b''.join([rec(b'\0', 174, 2048, 2), rec(b'\1', 170, 4096, 2), *many(57), bytes((44, 0))]).ljust(2048, b'\7'),
    **directory(172, 1, (170, 4096), many(3)), **directory(175, 10, (170, 4096), many(560)), **directory(190, 5, (170, 4096), many(254)),
    198: bytes((40, 0)) + bytes(range(1, 39)) + bytes((33,)) + b'\xFF' * 2007, 199: rec(b'\0', 199, 2048, 2).ljust(2048, b'\0')}
SMALL = {**volume(170, 2048), **directory(170, 1, (170, 2048), [rec(b'A.BIN;1', 200, 5000), rec(b'SUB', 171, 2048, 2), rec(b'SOUND.DA;1', 560, 20480, xa=(0x40, 0)),
                                                                rec(b'BIG.BIN;1', 210, 250 * 2048)]),
         **directory(171, 1, (170, 2048), [rec(b'B.BIN;1', 205, 2048)])}

DISCS = [
    # Data, then audio with pauses and indexes
    Disc([(1, 0x41, {1: 150}), (2, 0x01, {0: 500, 1: 530, 2: 560, 3: 575}), (3, 0x01, {1: 600}),
          (4, 0x01, {0: 640, 1: 645, 2: 660})], 700, SMALL),
    # Audio only, first track 3
    Disc([(3, 0x01, {1: 150, 2: 170}), (4, 0x01, {0: 200, 1: 210})], 260),
    # One data track: without a volume, and with many files
    Disc([(1, 0x41, {1: 150})], 800, volume(170, 2048, b'\1CD-01\1\0')),
    Disc([(1, 0x41, {1: 150})], 800, BIG),
]
# One letter of the name wrong, each in turn
ALMOST = [Disc([(1, 0x41, {1: 150})], 200, {150: (SATURN[:i] + bytes((SATURN[i] ^ 1,)) + SATURN[i + 1:]).ljust(2048, b' ')}) for i in range(16)]


def disc_line(d):
    tr = [c << 24 | i[1] - 150 for _, c, i in d.tracks]
    ix = [n << 24 | a - 150 for _, _, i in d.tracks for n, a in sorted(i.items())]
    return ' '.join(map(str, ['disc', d.first, d.last, d.leadout, len(ix), *tr, *ix]))


def subheader(fad):                             # As cdb_host.c's make()
    return (fad % 4, fad // 2 % 3, fad * 37 & 255, fad // 5 % 7) if fad % 3 else (0x55, 0x66, 0x77, 0x88)


def disc_sector(fad):
    return Sector(fad, fad, 2, subheader(fad)) if fad % 3 else Sector(fad, fad, 1)


def host_sectors(first, num):
    def secs(k):
        out = []
        for i in range(num):
            n, s = 1000000 + first + i, first + i
            if k == 0: out.append(Sector(n, 0))
            elif k == 1: out.append(Sector(n, 0, 2, subheader(s)))
            else:
                x = disc_sector(s)
                out.append(Sector(n, (12 * 60 + 34) * 75 + i // 10 % 7 * 10 + i % 10, x.mode, x.sub))
        return out
    return secs


class Bad(Exception): pass


class Run:
    """Commands go to the model at once and are kept for the C"""
    def __init__(self):
        self.m, self.lines, self.want, self.cur = CdBlock(), [], [], None
        self.do('power')

    def disc(self, d):
        self.cur = d
        self.lines.append(disc_line(d)); self.want.append('disc')
        for fad, b in d.fs.items():
            for i in range(0, 2048, 512):
                if any(b[i:i + 512]): self.lines.append(f'fs {fad} {i} {b[i:i + 512].hex()}'); self.want.append('fs')

    def do(self, name, *a):
        m = self.m
        if name == 'power': r, x = m.power()
        elif name == 'lid': r, x = m.lid_(a[0], self.cur if len(a) > 1 and a[1] else None)
        elif name == 'sector': r, x = m.sector(a[0] if a else 0, disc_sector)
        elif name == 'put': r, x = m.put(a[0], a[1], host_sectors(a[2], a[1]))
        else: r, x = getattr(m, {'range': 'range_', 'len': 'len_', 'del': 'del_'}.get(name, name))(*a)
        self.lines.append(' '.join(map(str, (name, *a))))
        self.want.append(f'{name} {r} [{x}] {m.state()}')
        self.r, self.x, self.h, m.h = r, x, m.h, 0
        return r

    def finish(self, host):
        p = subprocess.run([host], input='\n'.join(self.lines) + '\n', capture_output=True, text=True)
        got = p.stdout.split('\n')
        for i, w in enumerate(self.want):
            g = got[i] if i < len(got) else '(nothing) ' + p.stderr[:1500]
            if g != w:
                before = '\n'.join(self.lines[max(0, i - 8):i + 1])
                raise Bad(f'command {i}:\n{before}\n  C:     {g[:900]}\n  model: {w[:900]}')
        if p.returncode: raise Bad('the host program failed: ' + p.stderr[:1500])

    # For the cases by hand
    def ck(self, what, got, want):
        self.n = getattr(self, 'n', 0) + 1
        if got != want: raise Bad(f'{what}: {got}, not {want} (after: {self.lines[-1]})')

    def report(self, what, *want): self.ck(what, self.m.report()[:len(want)], want)
    def names(self, p): return [s.name for s in self.m.parts[p]]
    def periods(self, n=1):
        for _ in range(n): self.do('period')
    def sectors(self, n):
        for _ in range(n): self.do('sector')
    def ready(self, d=DISCS[0]):
        """A disc in, looked at: PAUSE"""
        self.disc(d); self.do('lid', 0, 1); self.periods(3)
        return self


def by(*parts):
    """(value, bytes) ... in a row"""
    return b''.join(v.to_bytes(n, 'big') for v, n in parts)

def pos3(k, v): return {DFL: 0, FAD: 0x800000 | v, TNO: v, NOCHG: 0xFFFFFF}[k], 3


class CrRun(Run):
    """The same through CR1-CR4. A transfer of the CD block's own words (TOC, subcode) counts too"""
    own = None

    def report8(self, flags=0):
        s, *r, fad = self.m.report()
        return by((s | flags | (0x40 if not flags and (self.m.xfer or self.own) else 0), 1), *((v, 1) for v in r), (fad, 3))

    def cr(self, cmd, r, data=None, extra=0):
        """cmd: 8 bytes; r: OK, WAIT, REJECT; data: bytes 1-7 of a response that is not the report"""
        assert len(cmd) == 8, cmd
        m = self.m
        a, b = (int.from_bytes(cmd[i:i + 4], 'big', signed=True) for i in (0, 4))
        rep = self.report8(0x80 if r == WAIT else 0)
        want = b'\xFF' * 8 if r == REJECT else rep if r == WAIT or data is None else rep[:1] + data
        assert len(want) == 8, (cmd, want)
        hw = 3 if self.own else 0 if not m.xfer else 2 if m.xfer['put'] else 1
        self.lines.append(f'cr {a} {b} {extra}')
        self.want.append(f'cr {hw} [{want.hex()}] {m.state()}')
        self.seen = getattr(self, 'seen', collections.Counter())
        self.seen[cmd[0], r] += 1
        self.h, m.h = m.h, 0

    def ownwords(self, w):
        self.lines.append('own'); self.want.append(f'own 0 [{w}] {self.m.state()}')

    def do(self, name, *a):
        m, z = self.m, (0, 1)
        if name == 'play': a = [v for k in (0, 2) for v in ((DFL, 0) if a[k:k + 2] == (TNO, 0) else a[k:k + 2])] + [a[4]]
        if name == 'seek' and tuple(a) == (TNO, 0): a = DFL, 0      # The same bytes
        cmd = {
            'init': lambda f, s, e, r: by((4, 1), (f, 1), (s, 2), z, z, (e, 1), (r, 1)),
            'open': lambda: by((5, 1), (0, 7)),
            'play': lambda k1, v1, k2, v2, mode: by((0x10, 1), pos3(k1, v1), (mode, 1), pos3(k2, v2)),
            'seek': lambda k, v: by((0x11, 1), pos3(k, v), (0, 4)),
            'scan': lambda d: by((0x12, 1), (d, 1), (0, 6)),
            'setcd': lambda i: by((0x30, 1), (0, 3), (i, 1), (0, 3)),
            'range': lambda i, f, n: by((0x40, 1), (f, 3), (i, 1), (n, 3)),
            'subh': lambda i, fn, cn, sm, sv, cm, cv: bytes((0x42, cn, sm, cm, i, fn, sv, cv)),
            'mode': lambda i, m: bytes((0x44, m, 0, 0, i, 0, 0, 0)),
            'con': lambda i, w, y, n: bytes((0x46, w, y, n, i, 0, 0, 0)),
            'resetsel': lambda f, p: bytes((0x48, f, 0, 0, p, 0, 0, 0)),
            'calc': lambda p, o, n: by((0x52, 1), z, (o, 2), (p, 1), z, (n, 2)),
            'search': lambda p, o, f: by((0x55, 1), z, (o, 2), (p, 1), (f, 3)),
            'len': lambda g, p: bytes((0x60, g, p, 0, 0, 0, 0, 0)),
            'get': lambda p, o, n, d: by((0x63 if d else 0x61, 1), z, (o, 2), (p, 1), z, (n, 2)),
            'del': lambda p, o, n: by((0x62, 1), z, (o, 2), (p, 1), z, (n, 2)),
            'put': lambda i, n, s: by((0x64, 1), (0, 3), (i, 1), z, (n, 2)),
            'chdir': lambda i, f: by((0x70, 1), (0, 3), (i, 1), (f, 3)),
            'rddir': lambda i, f: by((0x71, 1), (0, 3), (i, 1), (f, 3)),
            'rdfile': lambda i, f, o: by((0x74, 1), (o, 3), (i, 1), (f, 3)),
            'abort': lambda: by((0x75, 1), (0, 7)),
            'check': lambda: by((0xE0, 1), (0, 7)),
            'copy': lambda p, o, n, t, mv: by((0x66 if mv else 0x65, 1), (t, 1), (o, 2), (p, 1), z, (n, 2)),
        }.get(name)
        if cmd:
            if self.own and name in ('get', 'put'): r, x = WAIT, ''
            elif name == 'put': r, x = m.put(a[0], a[1], host_sectors(a[2], a[1]))
            else: r, x = getattr(m, {'range': 'range_', 'len': 'len_', 'del': 'del_'}.get(name, name))(*a)
            if name == 'init' and a[0] & 0x81 == 1: self.own = None
            self.cr(cmd(*a), r, extra=a[2] if name == 'put' else 0)
            h = self.h
            if name == 'calc': self.cr(by((0x53, 1), (0, 7)), OK, by((m.size, 3), (0, 4)))
            if name == 'search': p, o, f = m.search_; self.cr(by((0x56, 1), (0, 7)), OK, by(z, (o, 2), (p, 1), (f, 3)))
            self.h = h
        elif name == 'end':
            if self.own: r, x, self.own = min(a[0], self.own), '', None
            else: r, x = m.end(*a)
            self.cr(by((6, 1), (0, 7)), OK, by((r & 0xFFFFFF, 3), (0, 4)), a[0])
        elif name == 'scope':
            r, x = m.scope()
            first, n, end = map(int, x.split() or (0, 0, 0))
            self.cr(by((0x72, 1), (0, 7)), r, by(z, (n, 2), (end, 1), (first, 3)))
        elif name == 'finfo':
            r, x = m.finfo(*a)
            if self.own or m.xfer: r = WAIT
            if r == OK: self.own = len(x) // 4; m.h |= DRDY
            self.cr(by((0x73, 1), (0, 4), (a[0], 3)), r, by((len(x) // 4, 3), (0, 4)))
            h = self.h
            if r == OK: self.ownwords(x)
            self.h = h
        elif name in ('toc', 'subq'):
            r, x = getattr(m, name)()
            if self.own or m.xfer: r = WAIT
            n = 204 if name == 'toc' else 5
            if r == OK: self.own = n; m.h |= DRDY
            self.cr(by((2 if name == 'toc' else 0x20, 1), (0, 7)), r, by((n, 3), (0, 4)))
            h = self.h
            if r == OK:
                w = ['ffffffff'] * 102
                for t in x.split() if name == 'toc' else ():
                    if '=' in t: i, v = t.split('='); w[int(i)] = v
                self.ownwords(''.join(w) if name == 'toc' else x)
            if name == 'toc':
                s = m.toc()
                for i in range(4):
                    v = 'ffffffff' if i > 1 or s[0] else s[1].split()[i - 2]
                    self.cr(by((3, 1), (i, 1), (0, 6)), s[0], bytes(3) + bytes.fromhex(v))
            self.h = h
        elif name == 'filter':
            r, x = m.filter(*a)
            fad, num, fn, cn, sm, sv, cm, cv, mode, yes, no = map(int, x.split())
            for c, d in ((0x41, by((fad, 3), z, (num, 3))), (0x43, bytes((cn, sm, cm, 0, fn, sv, cv))),
                         (0x45, bytes((mode, 0, 0, 0, 0, 0, 0))), (0x47, bytes((0, yes, no, 0, 0, 0, 0)))):
                self.cr(bytes((c, 0, 0, 0, a[0], 0, 0, 0)), r, d)
        elif name == 'checked':
            r, x = m.checked()
            self.cr(b'\xE1' + bytes(7), OK, bytes((0, 0, int(x), 0, 0, 0, 0)))
        elif name == 'info':
            r, x = m.info(*a)
            fad, *s = map(int, x.split() or [0] * 5)
            self.cr(by((0x54, 1), z, (a[1], 2), (a[0], 1), (0, 3)), r, by((fad, 3), *((v, 1) for v in s)))
        else: return super().do(name, *a)
        # What can be asked at any time
        k, h = len(self.lines) % 11, self.h
        if k == 0: self.cr(bytes(8), OK)
        elif k == 1: self.cr(b'\x50' + bytes(7), OK, by(z, (m.free(), 2), (24, 1), z, (200, 2)))
        elif k == 2:
            p = len(self.lines) // 11 % 25
            self.cr(bytes((0x51, 0, 0, 0, p, 0, 0, 0)), REJECT if p > 23 else OK, by((0, 5), (len(m.parts[p]) if p < 24 else 0, 2)))
        elif k == 3: self.cr(b'\x31' + bytes(7), OK, bytes((0, 0, 0, m.cd, 0, 0, 0)))
        elif k == 4: self.cr(b'\x32' + bytes(7), OK, bytes((0, 0, 0, m.last, 0, 0, 0)))
        elif k == 5: self.cr(b'\x01' + bytes(7), OK, bytes((0, 2, 1, 0, 0, 4, 0)))
        elif k == 6: self.cr(b'\x67' + bytes(7), OK, bytes(7))
        elif k == 7:
            c = (0x13, 0x33, 0x57, 0x69, 0x76, 0x90, 0x99, 0xA0, 0xE2, 0xFF)[len(self.lines) // 11 % 10]
            self.cr(bytes((c, 1, 2, 3, 4, 5, 6, 7)), REJECT)
        elif k == 8 and not m.job: m.h |= EFLS; self.cr(b'\x75' + bytes(7), OK)
        elif k == 9: m.h |= 0x800; self.cr(bytes((0xE0, 0, 0, 1, 0, 0, 0, 0)), OK)
        else: v = len(self.lines) // 11 % 2; self.cr(bytes((0xE1, 0, 0, v, 0, 0, 0, 0)), OK, bytes((0, 0, 0 if v else m.kind, 0, 0, 0, 0)))
        self.r, self.x, self.h = r, x, h
        return r


# ==== By hand ====================================================================================
FF = (255, 255, 255, 255, 0xFFFFFF)

def lid(t):
    t.report('power on', BUSY)
    t.ck('no TOC before the disc is looked at', t.do('toc'), WAIT)
    t.disc(DISCS[0])
    t.do('lid', 0, 1); t.report('disc in', BUSY)
    t.periods(2); t.report('after the TOC: PAUSE at 150', PAUSE, 0x80, 0x41, 1, 1, 150)
    t.do('lid', 1, 0); t.report('lid open', OPEN, *FF)
    t.ck('DCHG and EFLS', t.h, DCHG | EFLS)
    t.ck('TOC with the lid open: all FFh', (t.do('toc'), t.x), (OK, 'ffffffff ffffffff'))
    t.do('end', 0)
    t.do('play', FAD, 200, FAD, 5, 0); t.report('a command waits for the lid', BUSY)
    t.do('lid', 1, 0); t.report('told again that it is open', OPEN, *FF)
    t.do('lid', 0, 1); t.periods(30); t.report('then it runs', PLAY, 0x80, 0x41, 1, 1, 200)
    t.do('lid', 1, 0); t.do('lid', 0, 0); t.report('no disc', NODISC, *FF)
    t.ck('TOC without a disc: the same', (t.do('toc'), t.x), (OK, 'ffffffff ffffffff'))
    t.do('seek', FAD, 200); t.report('a command without a disc', BUSY)
    t.do('lid', 1, 0); t.report('and the tray is open', OPEN)

def toc(t):
    t.ready(); t.do('toc')
    w = t.x.split()
    t.ck('track 1', w[0], '0=41000096'); t.ck('track 2, its index 1', w[1], '1=01000212')
    t.ck('A0, A1, A2', w[4:7], ['99=41010000', '100=01040000', '101=010002bc'])
    t.ck('sessions', w[7:], ['010002bc', '01000096'])

def play(t):
    t.ready(); t.do('setcd', 0)
    t.do('play', FAD, 160, FAD, 4, 0); t.report('BUSY first', BUSY)
    t.periods(); t.report('then SEEK, the target position', SEEK, 0, 0x41, 1, 1, 160)
    t.periods(R.SEEK_PERIODS); t.report('PLAY', PLAY, 0x80, 0x41, 1, 1, 160)
    t.do('sector'); t.ck('2x for data', t.x, '160@1'); t.ck('CSCT', t.h, CSCT)
    t.report('FAD: one after the last stored', PLAY, 0x80, 0x41, 1, 1, 161)
    t.sectors(2); t.do('sector'); t.ck('PEND with the last', t.h, CSCT | PEND)
    t.report('PAUSE one after the end', PAUSE, 0x80, 0x41, 1, 1, 164)
    t.ck('4 sectors', t.names(0), [160, 161, 162, 163]); t.ck('last partition', t.m.last, 0)
    t.do('play', NOCHG, 0, NOCHG, 0, 0x7F); t.periods()
    t.report('resuming outside the range is refused', PAUSE); t.ck('PEND', t.h, PEND | SCDQ)
    t.do('init', 0x10, 0xFFFF, 255, 255); t.do('play', FAD, 160, FAD, 4, 0); t.periods(12); t.do('sector')
    t.ck('standard speed', t.x, '160@0')
    t.do('play', FAD, 170, FAD, 0, 0); t.periods(12); t.report('end before start: PAUSE there', PAUSE, 0x80, 0x41, 1, 1, 170)

def repeat(t):
    t.ready(); t.do('setcd', 3); t.do('play', FAD, 150, FAD, 2, 2); t.periods(12)
    for k in range(3):
        t.report('repeat count', PLAY, 0x80 | k); t.sectors(1); t.do('sector'); t.periods(12)
    t.report('played three times', PAUSE, 0x82); t.ck('6 sectors', len(t.m.parts[3]), 6)
    t.do('play', FAD, 150, FAD, 1, 15); t.periods(12)
    t.report('cleared with a new range', PLAY, 0x80)
    for k in range(20): t.do('sector'); t.periods(12)
    t.report('endless, the count stays at 14', PLAY, 0x8E)
    t.do('seek', NOCHG, 0); t.periods(); t.report('pause', PAUSE)
    t.do('play', NOCHG, 0, NOCHG, 0, 0x7F); t.periods(); t.report('and on: no seek', PLAY, 0x8E)

def positions(t):
    t.ready()
    for (k, v), fad in [((FAD, 10), 150), ((FAD, 9999), 700), ((TNO, 0x0200), 530), ((TNO, 0x0202), 560),
                        ((TNO, 0x0209), 600), ((TNO, 0x0409), 700), ((TNO, 0x0063), 530), ((TNO, 0x0900), 645),
                        ((TNO, 0x0105), 530)]:
        t.do('seek', k, v); t.periods(12)
        t.ck(f'seek {k} {v:#x}', (t.m.st, t.m.fad), (PAUSE, 645 if (k, v) == (TNO, 0x900) else fad))
    # Ends: track 2's index 2, the whole track with the next one's pause, track 0, past the disc
    for a, b, end in [(0x201, 0x202, 574), (0x201, 0x200, 599), (0x301, 0x300, 639), (0x201, 0, 699), (0x201, 0x909, 699),
                      (0x100, 0x100, 499)]:
        t.do('play', TNO, a, TNO, b, 0); t.periods(12); t.ck(f'end of {b:#x}', t.m.hi(), end)
    t.do('play', FAD, 100, DFL, 0, 0) ; t.periods(); t.ck('start below 150', (t.m.lo(), t.m.hi()), (150, 699))
    t.do('play', FAD, 100, FAD, 10, 0); t.periods(); t.ck('its end from 150', t.m.hi(), 159)
    t.ck('FAD with a track', t.do('play', TNO, 0x100, FAD, 5, 0), REJECT)
    t.ck('and with the held one', t.do('play', TNO, 0x100, NOCHG, 0, 0), REJECT)
    t.do('seek', FAD, 510); t.periods(12); t.report("a track's pause: index 0", PAUSE, 0, 1, 2, 0, 510)
    t.do('subq'); t.ck('subcode Q', t.x, '01020000001400' + '%06x' % 510)
    t.do('seek', FAD, 700); t.periods(12); t.report('the lead-out', PAUSE, 0, 1, 0xAA, 1, 700)

def audio(t):
    t.ready(); t.do('setcd', 0); t.do('play', TNO, 0x201, TNO, 0x201, 0); t.periods(12)
    t.report('audio', PLAY, 0, 1, 2, 1, 530); t.do('sector'); t.ck('1x', t.x, '530@0')
    t.ck('no CSCT', t.h, 0); t.ck('not stored', t.m.free(), 200); t.sectors(29)
    t.report('index 1 played', PAUSE, 0, 1, 2, 2, 560)
    t.do('put', 0, 200, 0); t.do('end', 0); t.do('play', TNO, 0x201, TNO, 0x201, 0); t.periods(12); t.sectors(3)
    t.report('a full buffer does not stop audio', PLAY, 0, 1, 2, 1, 533)

def standby(t):
    t.ready(); t.do('seek', FAD, 300); t.periods(12)
    t.do('second', 179); t.report('179 s', PAUSE); t.do('second', 1); t.report('180 s', STANDBY, 0x80, 0x41, 1, 1, 300)
    t.do('init', 0, 5, 255, 255); t.periods(); t.report('a drive command: PAUSE', PAUSE)
    t.do('second', 5); t.report('5 s', STANDBY)
    t.do('seek', DFL, 0); t.periods(); t.report('stop: home', STANDBY, *FF)
    t.do('seek', NOCHG, 0); t.periods(12); t.report("from home: the disc's start", PAUSE, 0x80, 0x41, 1, 1, 150)

def full(t):
    t.ready(); t.do('setcd', 0); t.do('play', FAD, 150, FAD, 300, 0); t.periods(12)
    t.sectors(199); t.report('199', PLAY); t.do('sector')
    t.ck('BFUL with the 200th', t.h, BFUL | CSCT); t.report('PAUSE', PAUSE, 0x80, 0x41, 1, 1, 350)
    t.do('second', 1000); t.report('no standby', PAUSE)
    t.ck('nothing read', t.do('sector'), 0)
    t.do('get', 0, 0, 1, 1); t.report('room only when the transfer ends', PAUSE); t.do('end', 1024)
    t.report('and on by itself', PLAY); t.do('sector'); t.report('full again', PAUSE, 0x80, 0x41, 1, 1, 351)
    t.do('del', 0, 0, 100); t.report('deleting too', PLAY); t.ck('free', t.m.free(), 100)
    t.do('get', 0, 0, 100, 0); t.do('del', 0, 0, 100); t.ck("a transfer's sectors keep their room", t.m.free(), 100)
    t.do('end', 0); t.ck('until it ends', t.m.free(), 200)

def errors(t):
    t.ready(); t.do('setcd', 0); t.do('init', 0, 0, 0, 2); t.do('play', FAD, 150, DFL, 0, 0); t.periods(12)
    t.do('sector', 1); t.report('RETRY', RETRY, 0x80, 0x41, 1, 1, 150); t.do('sector', 1); t.do('sector')
    t.report('the second retry is good', PLAY, 0x80, 0x41, 1, 1, 151)
    for _ in range(3): t.do('sector', 1)
    t.report('two retries', ERROR, *FF); t.periods(20); t.report('stays', ERROR)
    t.do('seek', NOCHG, 0); t.periods(); t.report('until a command', PAUSE)
    t.do('init', 0, 0, 0, 0x41); t.do('play', FAD, 150, DFL, 0, 0); t.periods(12)
    t.do('sector', 1); t.do('sector', 1); t.report('bit 6: the data all the same', PLAY, 0x80, 0x41, 1, 1, 151)
    t.do('init', 0, 0, 0, 0x80); t.do('play', FAD, 150, DFL, 0, 0); t.periods(12)
    for _ in range(300): t.do('sector', 1)
    t.report('endless', RETRY)

def filters(t):
    t.ready(); t.do('filter', 5); t.ck('at first', t.x, '0 0 0 0 0 0 0 0 0 5 255')
    t.do('setcd', 0); t.do('range', 0, 155, 5); t.do('mode', 0, 0x40); t.do('con', 0, 3, 7, 1)
    t.do('subh', 1, 1, 0, 0, 0, 0, 0); t.do('mode', 1, 1)
    t.do('play', FAD, 150, FAD, 15, 0); t.periods(12); t.sectors(15)
    t.ck('a FAD range', t.names(7), [155, 156, 157, 158, 159])
    t.ck('the rest: file number 1', t.names(1), [a for a in range(150, 165) if a % 4 == 1 and a % 3 and not 155 <= a < 160])
    t.ck('others are deleted', t.m.last, NUL)
    t.do('mode', 1, 0x11); t.do('resetsel', 4, 0); t.do('play', FAD, 150, FAD, 15, 0); t.periods(12); t.sectors(15)
    t.ck('reversed', t.names(1), [150, 151, 152, 153, 154, 160, 162, 163, 164]); t.do('mode', 1, 0x4C); t.do('subh', 1, 0, 0, 0xF, 2, 0, 0)
    t.do('range', 1, 0, 0); t.do('resetsel', 4, 0); t.do('play', FAD, 150, FAD, 5, 0); t.periods(12); t.sectors(5)
    t.ck('a range of 0 passes nothing', t.m.free(), 200); t.do('mode', 1, 4)
    t.do('play', FAD, 150, FAD, 40, 0); t.periods(12); t.sectors(40)
    t.ck('submode, masked', t.names(1), [a for a in range(150, 190) if a % 3 and (a * 37 & 15) == 2])
    t.do('mode', 1, 0x80); t.do('filter', 1); t.ck('initialised, still connected', t.x, '0 0 0 0 0 0 0 0 0 1 255')
    t.do('setcd', 1); t.do('filter', 0); t.ck('an input has one source', t.x.split()[-1], '255')
    t.do('con', 0, 2, 0, 1); t.ck('the newest', t.m.cd, NUL)
    t.ck('no such filter', t.do('setcd', 24), REJECT); t.ck('nor partition', t.do('con', 0, 1, 24, 0), REJECT)

def buffer(t):
    t.ready(); t.do('setcd', 0); t.do('play', FAD, 150, FAD, 6, 0); t.periods(12); t.sectors(6)
    t.ck('an empty partition', t.do('del', 1, 0, 1), WAIT); t.ck('not there', t.do('info', 0, 6), WAIT)
    t.ck('too many', t.do('get', 0, 4, 3, 0), WAIT)
    t.do('info', 0, END); t.ck('the last', t.x, '155 3 2 103 3')
    t.do('info', 0, 0); t.ck('mode 1 has no subheader', t.x, '150 0 0 0 0')
    # 151: submode D3, form 1; 152: F8, form 2; 154: 42; 155: 67, form 2
    t.do('calc', 0, 0, END); t.ck('words', t.m.size, 4 * 1024 + 2 * 1162)
    t.do('len', 3, 255); t.do('calc', 0, 1, 2); t.ck('2352 bytes', t.m.size, 2 * 1176)
    t.do('len', 0, 255); t.do('get', 0, 0, 3, 0); t.ck('one transfer at a time', t.do('get', 0, 0, 1, 0), WAIT)
    t.do('end', 2000); t.ck('mode 1, form 1, form 2', t.x, '150:16:1024 151:24:1024 152:24:1162 ')
    t.ck('words the host took', t.r, 2000); t.ck('EHST', t.h, EHST); t.ck('no transfer', t.do('end', 0), -1)
    t.do('search', 0, 0, 153); t.ck('search', t.x, '0 3 153'); t.do('search', 0, 4, 153); t.ck('none', t.x, '0 65535 0')
    t.do('get', 0, 1, 2, 1); t.ck('get and delete', t.names(0), [150, 153, 154, 155]); t.do('end', 0)
    t.ck('also when cut short', t.m.free(), 196)
    t.do('copy', 0, 0, 2, 4, 0); t.ck('copy', (t.names(0), t.names(4), t.m.free()), ([150, 153, 154, 155], [150, 153], 194))
    t.do('copy', 0, END, 1, 4, 1); t.ck('move', (t.names(0), t.names(4)), ([150, 153, 154], [150, 153, 155]))
    t.do('con', 6, 1, NUL, 0); t.do('copy', 4, 0, END, 6, 1); t.ck('move to nowhere', (t.names(4), t.m.free()), ([], 197))
    t.do('put', 2, 197, 0); t.ck('put', t.h, DRDY); t.ck('its room', t.m.free(), 0); t.do('end', 5)
    t.ck('all of them, cut short too', len(t.m.parts[2]), 197)
    t.ck('no room to put', (t.do('put', 2, 1, 0), t.h), (WAIT, 0))
    t.ck('nor to copy', (t.do('copy', 0, 0, 1, 4, 0), t.h), (WAIT, 0)); t.ck('but to move', t.do('copy', 0, 0, 1, 0, 1), OK)
    t.do('resetsel', 0, 2); t.ck('one partition', t.m.free(), 197)
    t.do('play', FAD, 150, FAD, 9, 0); t.periods(12); t.do('sector'); t.do('put', 2, 196, 0)
    t.do('sector'); t.ck('a put took the room', (t.h, t.m.fad, t.m.free()), (BFUL, 151, 0)); t.do('end', 0)
    t.do('del', 2, 0, 1); t.report('room again', PLAY); t.do('sector'); t.ck('that sector', t.names(0)[-2:], [150, 151])

def reset(t):
    t.ready(); t.do('setcd', 2); t.do('len', 3, 3); t.do('play', FAD, 150, DFL, 0, 15); t.periods(12); t.sectors(5)
    t.do('init', 1, 0, 0, 0); t.ck('ESEL', t.h, ESEL)
    t.ck('all back', (t.m.free(), t.m.cd, t.m.last, t.m.len, t.m.range), (200, NUL, NUL, [0, 0], [150, None]))
    t.periods(); t.report('and pausing', PAUSE)

def scan(t):
    t.ready(); t.do('play', FAD, 200, FAD, 100, 0); t.periods(12); t.do('scan', 0); t.periods(3)
    t.report('SCAN: no CD-ROM flag', SCAN, 0, 0x41, 1, 1, 224); t.periods(7); t.report('the end', PAUSE, 0x80, 0x41, 1, 1, 300)
    t.ck('PEND', t.h, PEND | SCDQ)
    t.do('play', FAD, 200, FAD, 100, 0); t.periods(12); t.do('scan', 1); t.periods(1); t.do('period')
    t.report('back past the start', PAUSE, 0x80, 0x41, 1, 1, 200); t.ck('PEND', t.h, PEND | SCDQ)

def files(t):
    def go(name, *a, n=12):                     # Until it has ended
        r = t.do(name, *a); h = t.h
        for _ in range(3 * n):
            if h & EFLS: break
            if t.m.st in (PLAY, RETRY): t.do('sector')
            else: t.do('period')
            h |= t.h
        t.ck(f'{name} {a}: it ends', (r, h & (EFLS | PEND), t.m.st), (OK, EFLS, PAUSE))
    root = 0xFFFFFF
    t.ready(DISCS[3])
    t.ck('nothing held at first', t.do('scope'), REJECT); t.ck('no file to read', t.do('rdfile', 0, 2, 0), REJECT)
    t.ck('no directory', (t.do('chdir', 0, 0), t.do('rddir', 0, 2)), (REJECT, REJECT))
    t.do('chdir', 2, root); t.report('it goes to the volume descriptor', BUSY, 0x80, 0x41, 1, 1, 166)
    t.ck('while it reads', (t.do('scope'), t.do('finfo', 0), t.do('chdir', 0, root)), (WAIT, WAIT, WAIT))
    t.periods(12); t.do('sector'); t.report('then to the root', BUSY, 0x80, 0x41, 1, 1, 170); t.ck('not the end', t.h, CSCT)
    t.periods(12); t.do('sector'); t.do('sector'); t.ck('EFLS', t.h, CSCT | EFLS); t.report('PAUSE behind it', PAUSE, 0x80, 0x41, 1, 1, 172)
    t.do('scope'); t.ck('60 files, all', t.x, '2 60 1'); t.ck('nothing stored', t.m.free(), 200)
    t.do('filter', 2); t.ck('the filter', t.x, '170 2 0 0 0 0 0 0 64 2 255'); t.ck('gets the CD', t.m.cd, 2)
    t.do('finfo', 0); t.ck('the directory', t.x, '000000aa' '00001000' '00000002'); t.do('end', 0)
    t.do('finfo', 4); t.ck('a file', t.x, '00000194' '00000801' '00000000'); t.do('end', 0)
    t.do('finfo', 5); t.ck('CD-ROM XA', t.x, '0000019a' '00005000' '02010138'); t.do('end', 0)
    for i in 60, 61: t.do('finfo', i); t.ck('not its system use', t.x[16:], '0' * 8); t.do('end', 0)
    t.do('finfo', 6); t.ck('behind its extended attributes', t.x[:8], '000001ae'); t.do('end', 0)
    t.do('finfo', root); t.ck('all of them', len(t.x), 60 * 24); t.do('end', 0)
    t.ck('beyond', (t.do('finfo', 62), t.do('rdfile', 0, 62, 0)), (REJECT, REJECT)); t.ck('no such filter', t.do('rdfile', 24, 2, 0), REJECT)
    t.ck('a file is no directory', t.do('chdir', 0, 4), REJECT); t.ck('nor is one that XA says is none', t.do('chdir', 0, 15), REJECT)
    # Files
    go('rdfile', 1, 4, 0); t.ck('two sectors', t.names(1), [404, 405]); t.report('PAUSE behind it', PAUSE, 0x80, 0x41, 1, 1, 406)
    t.do('filter', 1); t.ck('its filter', t.x, '404 2 0 0 0 0 0 0 65 1 255')
    t.do('resetsel', 4, 0); go('rdfile', 1, 6, 1); t.ck('from its second', t.names(1), [432])              # (431 has another file number)
    t.do('resetsel', 4, 0)
    go('rdfile', 1, 2, 0); t.ck('an empty one', t.m.free(), 200); t.ck('not from there', (t.do('rdfile', 1, 2, 1), t.do('rdfile', 1, 3, 1)), (REJECT, REJECT))
    go('rdfile', 1, 5, 3, n=20); t.ck('interleaved, from its fourth', (t.names(1), t.m.fad), ([s for s in range(414, 424) if s % 3 and s % 4 == 1], 424))
    for k, a in (0, 410), (1, 411), (5, 417), (9, 423): go('rdfile', 1, 5, k, n=20); t.do('filter', 1); t.ck(f'from sector {k}', t.x.split()[:2], [str(a), str(424 - a)])
    t.do('resetsel', 4, 0); go('rdfile', 1, 16, 5); t.report('the disc ends first', PAUSE, 0x80, 0x41, 0xAA, 1, 800)
    go('rdfile', 1, 17, 0); t.ck('not on the disc', t.m.free(), 200 - len(t.names(1)))
    # Directories
    go('chdir', 0, 8, n=30); t.do('scope'); t.ck('254 of 560', t.x, '2 254 0'); t.do('finfo', 255); t.ck('the last', t.x[:8], '%08x' % 553); t.do('end', 0)
    t.ck('no more', t.do('finfo', 256), REJECT)
    go('rddir', 0, 300, n=30); t.do('scope'); t.ck('from 300 on', t.x, '300 254 0'); t.do('finfo', 299); t.ck('not 299', t.r, REJECT)
    t.do('finfo', 553); t.ck('553', t.x[:8], '%08x' % (300 + 551)); t.do('end', 0); t.do('finfo', 1); t.ck('its parent all the same', t.x[:8], '000000aa'); t.do('end', 0)
    go('rddir', 0, 1, n=30); t.do('scope'); t.ck('the first two are held anyway', t.x, '2 254 0')
    go('rddir', 0, 308, n=30); t.do('scope'); t.ck('just to the end', t.x, '308 254 1')
    go('rddir', 0, 561, n=30); t.do('scope'); t.ck('one', t.x, '561 1 1'); go('rddir', 0, 9999, n=30); t.do('scope'); t.ck('none', t.x, '9999 0 1')
    t.ck('none of them to get', t.do('finfo', root), REJECT); t.ck('no fid', t.do('rddir', 0, root), REJECT)
    go('chdir', 0, 1); t.do('scope'); t.ck('back up', t.x, '2 60 1')
    go('chdir', 0, 9, n=20); t.do('scope'); t.ck('exactly 254', t.x, '2 254 1'); go('chdir', 0, 1); go('chdir', 0, 14); t.do('scope'); t.ck('a directory of XA', t.x, '2 3 1')
    go('chdir', 0, 1); go('chdir', 0, 59); t.do('scope'); t.ck('a record across the end of a sector', t.x, '2 57 1')
    for bad in 10, 11, 12, 13:
        go('chdir', 0, root); go('chdir', 0, bad); t.ck('no good directory: nothing held', t.do('scope'), REJECT)
    # Broken off
    go('chdir', 0, root); t.do('rdfile', 3, 18, 0); t.periods(12); t.sectors(5); t.ck('again meanwhile', t.do('rdfile', 3, 4, 0), WAIT); n = len(t.names(3))
    t.do('abort'); t.ck('stopped', (t.h, t.names(3) == [], n), (EFLS, False, len(t.names(3)))); t.periods(); t.report('PAUSE', PAUSE, 0x80, 0x41, 1, 1, 505)
    t.ck('the files stay held', t.do('scope'), OK); t.do('chdir', 0, 8); t.periods(12); t.do('sector'); t.do('abort'); t.ck('but not then', t.do('scope'), REJECT)
    go('chdir', 0, root); t.do('rdfile', 3, 18, 0); t.do('play', FAD, 200, FAD, 2, 0); t.ck('another drive command ends it', t.h, EFLS)
    t.do('init', 1, 0, 0, 0); t.ck('a soft reset forgets them', t.do('scope'), REJECT)
    go('chdir', 0, root); t.do('play', FAD, 200, FAD, 2, 1); t.periods(12); go('rdfile', 0, 4, 0); t.do('play', NOCHG, 0, NOCHG, 0, 0x7F)
    t.ck('the play range is the whole disc', t.m.range, [150, None])
    # A full buffer
    t.do('init', 1, 0, 0, 0); go('chdir', 0, root); t.do('put', 5, 199, 0); t.do('end', 0); t.do('rdfile', 0, 18, 0); t.periods(12); t.sectors(20)
    t.ck('full', (t.m.free(), t.m.st), (0, PAUSE)); t.do('resetsel', 0, 5); t.report('and on', PLAY); t.do('sector', 1); t.ck('an error ends it', t.h, EFLS)
    # Other discs
    t.do('lid', 1, 0); t.ck('no disc, no files', (t.do('scope'), t.do('chdir', 0, root)), (REJECT, WAIT))
    t.disc(DISCS[1]); t.do('lid', 0, 1); t.periods(12); t.do('chdir', 0, root); t.ck('audio only: at once', (t.h, t.do('scope')), (EFLS, REJECT))
    t.do('lid', 1, 0); t.disc(DISCS[2]); t.do('lid', 0, 1); t.periods(12); go('chdir', 0, root); t.ck('no ISO 9660', t.do('scope'), REJECT)
    t.do('lid', 1, 0); t.disc(DISCS[0]); t.do('lid', 0, 1); t.periods(12); go('chdir', 0, root); t.do('rdfile', 0, 4, 0); t.periods(12)
    t.report('a file of CD audio plays', PLAY, 0, 1, 2, 2, 560); t.sectors(10); t.ck('EFLS at its end', (t.h, t.m.st), (EFLS, PAUSE))

def check(t):
    def found(what, v): t.do('checked'); t.ck(what, t.x, str(v))
    t.ck('the disc is still looked at', t.do('check'), WAIT)
    t.ready(DISCS[3]); found('not checked yet', 0)
    t.do('setcd', 0); t.do('play', FAD, 300, FAD, 5, 3); t.periods(12); t.sectors(2)
    t.ck('the check', (t.do('check'), t.h), (OK, 0)); t.report('goes to the first sector', BUSY, 0x80, 0x41, 1, 1, 150)
    t.ck('while it reads', (t.do('check'), t.do('chdir', 0, 0xFFFFFF)), (WAIT, WAIT)); found('not known yet', 0)
    t.periods(12); t.do('sector'); t.ck('EFLS, no PEND', t.h, CSCT | EFLS); t.report('PAUSE behind it', PAUSE, 0x80, 0x41, 1, 1, 151)
    found('a Saturn disc', 4); t.ck('the sector is not stored', t.names(0), [300, 301]); t.ck('CD device', t.m.cd, 0)
    t.do('init', 1, 0, 0, 0); found('a soft reset keeps it', 4); t.periods()
    t.do('chdir', 2, 0xFFFFFF); t.periods(12); t.do('sector'); t.periods(12); t.sectors(2); t.do('scope'); t.ck('files', t.r, OK)
    t.do('check'); found('forgotten when a new one begins', 0); t.ck('the files stay held', t.do('scope'), OK)
    t.do('finfo', 0); t.ck('and can be asked for', t.r, OK); t.do('end', 0)
    t.do('play', FAD, 200, FAD, 2, 0); t.ck('a drive command ends it', t.h, EFLS); found('nothing found', 0); t.ck('files', t.do('scope'), OK)
    t.periods(12); t.do('check'); t.periods(12); t.do('sector', 1); t.ck('a read error too', (t.h, t.m.st), (EFLS, ERROR)); found('nothing found', 0)
    t.do('check'); t.periods(12); t.do('sector'); found('and again', 4)
    t.do('put', 5, t.m.free(), 0); t.do('end', 0)
    t.do('check'); t.periods(11); t.ck('a full buffer: it waits', (t.m.free(), t.m.st, t.h & BFUL), (0, PAUSE, BFUL))
    t.do('resetsel', 0, 5); t.do('sector'); found('until there is room', 4)
    t.do('lid', 1, 0); found('the disc has gone', 0); t.ck('tray open: at once', (t.do('check'), t.h), (OK, EFLS))
    t.do('lid', 0, 0); t.ck('no disc: at once', (t.do('check'), t.h), (OK, EFLS)); found('no disc', 0)
    t.do('lid', 1, 0); t.disc(DISCS[1]); t.do('lid', 0, 1); t.periods(12); t.ck('audio only: at once', (t.do('check'), t.h), (OK, EFLS)); found('no Saturn disc', 0)
    for i, d in enumerate([DISCS[0], *ALMOST]):
        t.do('lid', 1, 0); t.disc(d); t.do('lid', 0, 1); t.periods(12); t.do('check'); t.periods(12); t.do('sector')
        t.ck('EFLS', t.h, CSCT | EFLS); found(f'another name, {i}', 0)
    t.do('open'); t.ck('the tray is to open', (t.do('check'), t.h), (OK, EFLS))

HAND = [lid, toc, play, repeat, positions, audio, standby, full, errors, filters, buffer, reset, scan, files, check]


# ==== Random =====================================================================================
def sequence(rng, steps, kind=Run):
    t = kind()
    t.disc(rng.choice(DISCS))
    if rng.random() < .9: t.do('lid', 0, 1)
    few = rng.choice([2, 4, 24])                # Partitions in use
    P = lambda: rng.randrange(few) if rng.random() < .97 else rng.choice([23, 24, 255])
    C = lambda: rng.choice([NUL, rng.randrange(few), rng.randrange(few)]) if rng.random() < .97 else 24
    N = lambda: rng.choice([0, 0, 0, 1, 2, 5, 60, 199, 200, END])
    def many(): return rng.choice([0, 1, 1, 2, 3, 10, 50, END, END])
    def pos(end=False):
        k = rng.choice([DFL, FAD, FAD, FAD, TNO, TNO, NOCHG])
        if k == FAD: return k, rng.choice([0, 1, 2, 5, 30, 300]) if end else rng.choice([0, 149, 150, 151, rng.randrange(150, 820), t.cur.leadout, 5000])
        return k, (rng.randrange(6) << 8 | rng.choice([0, 1, 1, 2, 3, 9, 99])) if k == TNO else 0
    def go():
        t.do('play', *pos(), *pos(True), rng.choice([0, 0, 1, 2, 15, 0x7F, 0x7F, 0x80, 0xFF, 0x81]))
        if rng.random() < .8: t.periods(rng.randrange(1, 14))
    def drive():
        k = rng.randrange(6)
        if k < 2: t.do('seek', *pos())
        elif k == 2: t.do('scan', rng.randrange(2))
        elif k == 3: t.do('init', rng.choice([0, 0, 0x10, 0x80, 1, 0x81]), rng.choice([0, 1, 10, 0xFFFF]), 255, rng.choice([255, 0, 1, 3, 0x41, 0x40, 0x80]))
        elif k == 4: t.periods(rng.randrange(1, 14))
        else: t.do('second', rng.choice([1, 9, 10, 179, 180]))
    def lid():
        k = rng.randrange(8)
        if k == 0: t.do('open')
        elif k == 1 or t.m.lid == 'open': t.do('lid', 1, 0)
        elif t.m.disc is None:
            if rng.random() < .5: t.disc(rng.choice(DISCS))
            t.do('lid', 0, int(rng.random() < .8))
    def read():
        for _ in range(rng.choice([1, 1, 3, 10, 40, 120])): t.do('sector', int(rng.random() < .01))
    def select():
        k = rng.randrange(9)
        if k == 0: t.do('setcd', C())
        elif k == 1: t.do('range', P(), rng.randrange(150, 700), rng.choice([0, 1, 20, 100, 400]))
        elif k == 2: t.do('subh', P(), rng.randrange(4), rng.randrange(3), rng.choice([0, 1, 0x20, 3]), rng.randrange(4), rng.choice([0, 1, 7]), rng.randrange(3))
        elif k == 3: t.do('mode', P(), rng.choice([0, 0, 1, 2, 4, 8, 0x10, 0x11, 0x40, 0x43, 0x51, 0x80, rng.randrange(256)]))
        elif k < 6: t.do('con', P(), rng.randrange(4), C(), C())
        elif k == 6: t.do('filter', P())
        elif k == 7: t.do('len', rng.choice([0, 1, 2, 3, 255, 4]), rng.choice([0, 1, 2, 3, 255]))
        elif rng.random() < .3: t.do('resetsel', rng.choice([0, 0, 4, 8, 0x10, 0x20, 0x40, 0x80, 0xFC]), P())
    def buf():
        k = rng.randrange(10)
        if k < 2: t.do('get', P(), N(), many(), rng.randrange(2))
        elif k < 4: t.do('end', rng.choice([0, 100, 1024, 10 ** 6]))
        elif k == 4: t.do('del', P(), N(), many())
        elif k < 7: t.do('copy', P(), N(), many(), P(), rng.randrange(2))
        elif k == 7: t.do('put', P(), rng.choice([0, 1, 2, 30, 200, 201]), rng.randrange(1000))
        elif k == 8: t.do('calc', P(), N(), many())
        else: t.do('search', P(), N(), rng.randrange(140, 820)); t.do('info', P(), N())
    def fid():
        f = t.m.files
        return rng.choice([0xFFFFFF, 0xFFFFFF, 0, 1, rng.randrange(20), *([f['first'] + rng.randrange(-1, len(f['held']) + 2)] * 4 if f else [])])
    def file():
        f = t.m.files
        dirs = [i + f['first'] for i, d in enumerate(f['held']) if d[5] & 0x82] if f else []
        k = rng.randrange(11)
        if k == 0 and rng.random() < .5: t.do('abort')
        elif k < 4: t.do('chdir', P(), rng.choice([0xFFFFFF, fid(), *dirs]))
        elif k == 4: t.do('rddir', P(), rng.choice([2, 2, 100, 300, 308, fid()]))
        elif k < 8: t.do('rdfile', P(), fid(), rng.choice([0, 0, 0, 1, 5]))
        elif k == 8: t.do('scope')
        else: t.do('finfo', fid())
        if k < 8 and t.m.job:
            for _ in range(rng.choice([0, 1, 2, 4])):
                if t.m.st == SEEK or t.m.st == BUSY: t.periods(12)
                for _ in range(rng.choice([1, 3, 12])): t.do('sector', int(rng.random() < .01))
    def ask(): t.do(rng.choice(['toc', 'subq', 'audio', 'audio', 'checked']))
    def chk():
        t.do('check')
        if t.m.job and rng.random() < .8:
            t.periods(rng.choice([1, 12])); t.do('sector', int(rng.random() < .1)); t.do('checked')
    while len(t.lines) < steps:
        rng.choices([go, drive, lid, read, select, buf, file, ask, chk], [2, 2, .3, 5, 4, 8, 3, .5, .3])[0]()
        if rng.random() < .1 and t.m.cd == NUL: t.do('setcd', rng.randrange(few))
    return t


def hand(a):
    host, i, kind = a
    t, err = kind(), None
    try: HAND[i](t); t.finish(host)
    except Bad as e: err = str(e)
    return HAND[i].__name__, getattr(t, 'n', 0), err


def job(a):
    host, seed, steps, kind = a
    seen = collections.Counter()
    t = sequence(random.Random(seed), steps, kind)
    for (c, r), n in getattr(t, 'seen', {}).items(): seen[f'command {c:02x} {("done", "WAIT", "REJECT")[r]}'] += n
    for w in t.want:
        f = w[w.index(']') + 2:].split() if ']' in w else None
        if f: seen['state ' + f[1][1:]] += 1; seen['free0'] += ' free0 ' in w
        if f:
            for b in range(1, 11): seen[f'hirq{b}'] += int(f[0][1:], 16) >> b & 1
    try: t.finish(host)
    except Bad as e: return seed, len(t.lines), seen, str(e)
    return seed, len(t.lines), seen, None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('host')
    ap.add_argument('--runs', type=int, default=400)
    ap.add_argument('--steps', type=int, default=1500)
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--jobs', type=int, default=min(6, os.cpu_count()))
    o = ap.parse_args()
    host, bad, checks = os.path.abspath(o.host), 0, 0
    with concurrent.futures.ProcessPoolExecutor(o.jobs) as ex:
        for name, n, err in ex.map(hand, [(host, i, k) for i in range(len(HAND)) for k in (Run, CrRun)]):
            checks += n
            if err: bad += 1; print(f'FAIL {name}: {err}')
    print(f'By hand: {len(HAND)} cases twice, {checks} checks, {bad} failed')
    seen, total, fails = collections.Counter(), 0, 0
    with concurrent.futures.ProcessPoolExecutor(o.jobs) as ex:
        for seed, n, s, err in ex.map(job, [(host, o.seed + i, o.steps, k) for i in range(o.runs) for k in (Run, CrRun)]):
            total += n; seen += s
            if err:
                fails += 1
                if fails <= 2: print(f'FAIL seed {seed}: {err}')
    print(f'Random: {o.runs} sequences twice, {total} commands, {fails} failed')
    need = [f'state {i}' for i in range(10)] + ['free0'] + [f'hirq{b}' for b in range(1, 11)]
    done = [0, 1, 2, 3, 4, 5, 6, 0x10, 0x11, 0x12, 0x20, 0x30, 0x31, 0x32, *range(0x40, 0x49), *range(0x50, 0x57), *range(0x60, 0x68),
            *range(0x70, 0x76), 0xE0, 0xE1]
    need += [f'command {c:02x} done' for c in done]
    need += [f'command {c:02x} WAIT' for c in (2, 3, 0x20, 0x52, 0x54, 0x55, *range(0x61, 0x67), *range(0x70, 0x75), 0xE0)]
    need += [f'command {c:02x} REJECT' for c in (0x10, 0x30, *range(0x40, 0x49), 0x51, 0x52, 0x54, 0x55, 0x60, *range(0x61, 0x67), *range(0x70, 0x75))]
    missing = [k for k in need if not seen[k]] if o.runs >= 100 else []
    if missing: print('Never happened:', ', '.join(missing))
    ok = not (bad or fails or missing)
    print('PASS' if ok else 'FAIL')
    return not ok


if __name__ == '__main__':
    sys.exit(main())
