#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model of the Saturn CD block's logic (Saturn Gate 10 step 3), written from Sega's
ST-38-R1 and ST-162 and not from cdb.c, which cdb_test.py compares with it. Section and table
numbers are ST-162's.

Everything is plain lists: a partition is a list of Sector objects, a transfer another. The
card, the slots and the reading ahead don't exist here: `sector` is the drive finishing the
sector at its current frame address.
"""
from dataclasses import dataclass, field, replace

BUSY, PAUSE, STANDBY, PLAY, SEEK, SCAN, OPEN, NODISC, RETRY, ERROR = range(10)
OK, WAIT, REJECT = 0, 1, 2
DRDY, CSCT, BFUL, PEND, DCHG, ESEL, EHST, ECPY, EFLS, SCDQ = (1 << b for b in range(1, 11))
DFL, FAD, TNO, NOCHG = 0, 1, 2, 3
NUL, END = 0xFF, 0xFFFF
SEEK_PERIODS, SCAN_STEP = 10, 12                # Ours, as in cdb.h
WORDS = {0: 1024, 1: 1168, 2: 1170, 3: 1176}


@dataclass
class Sector:
    name: int                                   # What the test tells sectors apart by
    fad: int
    mode: int = 0
    sub: tuple = (0, 0, 0, 0)                   # FN, CN, SM, CI


@dataclass
class Filter:
    yes: int
    no: int = NUL
    fad: int = 0
    num: int = 0
    sub: tuple = (0, 0, 0, 0, 0, 0)             # FN, CN, SM mask, value, CI mask, value
    mode: int = 0

    def passes(self, s):
        fn, cn, sm, ci = s.sub
        want = []
        if self.mode & 1: want.append(fn == self.sub[0])
        if self.mode & 2: want.append(cn == self.sub[1])
        if self.mode & 4: want.append(sm & self.sub[2] == self.sub[3])
        if self.mode & 8: want.append(ci & self.sub[4] == self.sub[5])
        good = all(want)
        if self.mode & 0x10: good = not good
        if self.mode & 0x40: good = good and self.fad <= s.fad < self.fad + self.num
        return good


class Disc:
    """tracks: (number, control/ADR, {index: FAD}); index 0 is the track's pause
    fs: {FAD: a data sector's 2048 bytes}, those that are not all zeros"""
    def __init__(self, tracks, leadout, fs=None):
        self.tracks, self.leadout, self.fs = tracks, leadout, fs or {}
        self.first, self.last = tracks[0][0], tracks[-1][0]
        self.by = {t: (c, i) for t, c, i in tracks}

    def begin(self, t):                         # With its pause
        return min(self.by[t][1].values()) if t in self.by else self.leadout

    def place(self, fad):
        """Control/ADR, track, index"""
        if fad >= self.leadout: return self.by[self.last][0], 0xAA, 1
        t = max((t for t in self.by if self.begin(t) <= fad), default=self.first)
        c, idx = self.by[t]
        return c, t, max((i for i, a in idx.items() if a <= fad), key=lambda i: idx[i], default=1)

    def data(self, fad):
        return bool(self.place(fad)[0] & 0x40)


class CdBlock:
    def __init__(self):
        self.disc = None
        self.st, self.fad, self.home, self.lid = BUSY, 150, False, None
        self.later, self.plan = None, []        # A command that waits; [periods, what then] ...
        self.parts = [[] for _ in range(24)]
        self.filters = [Filter(i) for i in range(24)]
        self.xfer = None
        self.aud = self.idle = 0
        self.full = False
        self.h = 0
        self.job = self.files = None            # A file command at work; the files held
        self.kind = 0                           # What the disc check found
        self.defaults()
        self.h = 0

    # ---- 5.5: what a soft reset sets back
    def defaults(self):
        self.xfer = None
        self.parts = [[] for _ in range(24)]
        self.filters = [Filter(i) for i in range(24)]
        self.cd = self.last = NUL
        self.range = [150, None]                # None: the disc's end
        self.kinds = [DFL, DFL]
        self.rep = self.rep_max = self.size = self.tries = 0
        self.len = [0, 0]
        self.search_ = (0, 0, 0)
        self.flags, self.standby, self.retry = 0, 180, 0

    # ---- The buffer
    def free(self):
        x = self.xfer
        here = {id(s) for p in self.parts for s in p}
        if x and x['put']: return 200 - len(here) - x['n']
        return 200 - len(here | {id(s) for s in x['secs']} if x else here)   # A transfer's keep their room

    def pick(self, p, pos, num):
        """The positions meant, or a refusal"""
        if p >= 24: return REJECT, None
        n = len(self.parts[p])
        if pos == END: pos = n - 1
        if n and num == END: num = n - pos
        if n == 0 or num <= 0 or pos + num > n: return WAIT, None
        return OK, range(pos, pos + num)

    def filter_(self, i, s):
        for _ in range(24):
            if i == NUL: return NUL
            q = self.filters[i]
            if q.passes(s): return q.yes
            i = q.no
        return NUL

    def words(self, s):
        """(first byte, words) with the length for getting (5.4, 8.2.7 7.1)"""
        g = self.len[0]
        if g == 0:
            if s.mode == 1: return 16, 1024
            return 24, 1162 if s.mode == 2 and s.sub[2] & 0x20 else 1024
        return {1: 16, 2: 12, 3: 0}[g], WORDS[g]

    # ---- The drive
    def lo(self): return min(max(self.job['at'] if self.job else self.range[0], 150), self.disc.leadout)
    def hi(self):
        last = self.job['at'] + self.job['n'] - 1 if self.job else self.range[1]
        return self.disc.leadout - 1 if last is None else min(last, self.disc.leadout - 1)
    def in_range(self): return self.lo() <= self.fad <= self.hi()

    def start_pos(self, kind, v):               # 6.4 4), 5)
        d = self.disc
        if kind == DFL: return 150
        if kind == FAD: return v
        t, x = v >> 8, v & 255
        if t == 0: t = d.first
        if not d.first <= t <= d.last: t, x = max(d.first, min(d.last, t)), 0
        idx = d.by[t][1]
        if (x or 1) in idx: return idx[x or 1]
        return d.by[t + 1][1][1] if t < d.last else d.leadout

    def end_pos(self, kind, v):
        d = self.disc
        if kind == DFL: return None
        if kind == FAD: return max(self.range[0], 150) + v - 1
        t, x = v >> 8, v & 255
        if t == 0: t = d.last
        if not d.first <= t <= d.last: t, x = max(d.first, min(d.last, t)), 0
        idx = d.by[t][1]
        later = [a for i, a in idx.items() if i > x]
        return (min(later) if x in idx and x and later else d.begin(t + 1)) - 1

    def begin(self, c):
        self.full = False
        went = self.home
        if self.home: self.fad, self.home = 150, False
        self.st = BUSY
        op = c[0]
        end = PAUSE
        self.told = False                       # Whether leaving the range is reported
        if op == 'play':
            (k1, v1), (k2, v2), mode = c[1:]
            old = list(self.range), self.rep_max
            if k1 != NOCHG: self.range[0], self.kinds[0] = self.start_pos(k1, v1), k1
            if k2 != NOCHG: self.range[1], self.kinds[1] = self.end_pos(k2, v2), k2
            if mode & 0x7F != 0x7F: self.rep_max = mode & 15
            if (list(self.range), self.rep_max) != old: self.rep = 0
            if k1 != NOCHG and not mode & 0x80: self.fad, went = self.lo(), True
            end, self.told = PLAY, True
        elif op == 'seek':
            k, v = c[1]
            if k == DFL or (k == TNO and v & 0xFFFF == 0):
                self.home, self.plan = True, [(1, STANDBY)]
                return
            if k != NOCHG:
                self.fad = min(max(self.start_pos(k, v), 150), self.disc.leadout)
                went = self.told = True
        elif op == 'scan':
            end, self.back = SCAN, c[1]
        elif op == 'file':
            self.range, self.kinds, self.rep, self.rep_max = [150, None], [DFL, DFL], 0, 0
            self.fad, went, end = self.lo(), True, PLAY
        self.plan = [(1, SEEK), (SEEK_PERIODS, end)] if went else [(1, end)]

    def drive(self, *c):
        self.break_off()
        if self.st == OPEN or self.lid == 'close': self.later, self.lid, self.st = c, 'close', BUSY
        elif self.st == NODISC or self.lid == 'open': self.lid, self.st = 'open', BUSY
        elif self.disc: self.begin(c)
        else: self.later = c
        return OK

    def play_on(self):
        self.st = PLAY
        self.no_room()

    def no_room(self):
        if self.disc.data(self.fad) and self.free() == 0:
            self.st, self.full, self.idle, self.h = PAUSE, True, 0, self.h | BFUL
            return True

    def pause(self):
        self.st, self.idle = PAUSE, 0

    def arrive(self, what):
        if what == PLAY:
            if self.in_range():
                self.tries = 0
                self.play_on()
                return
            self.break_off()
            what = PAUSE
        if what == PAUSE:
            self.pause()
            if self.told and not self.in_range(): self.h |= PEND
        else: self.st = what

    def room(self):
        if self.full and self.free():
            self.full = False
            self.play_on()

    # ---- Events
    def power(self): self.__init__(); return OK, ''

    def lid_(self, is_open, disc):
        self.job = self.files = None
        self.kind = 0
        if is_open:
            if self.lid != 'close': self.later = None
            self.disc, self.lid, self.plan, self.st, self.home, self.full = None, None, [], OPEN, False, False
            self.h |= DCHG | EFLS
        else:
            self.disc, self.lid, self.plan, self.full = disc, None, [], False
            if disc is None: self.st, self.later = NODISC, None
            else:
                self.fad = 150
                c, self.later = self.later or ('init',), None
                self.begin(c)
        return OK, ''

    def sector(self, bad, make):
        if self.st not in (PLAY, RETRY): return 0, ''
        out = f'{self.fad}@{int(self.disc.data(self.fad) and not self.flags & 0x10)}'
        if self.no_room(): return 1, out        # The host took the last room; read again later
        if bad:
            again = self.retry & 0x80 or self.tries < self.retry & 15
            if again:
                self.tries += 1
                self.st = RETRY
                return 1, out
            if not self.retry & 0x40:
                self.break_off()
                self.st = ERROR
                return 1, out
        self.tries = 0
        if self.disc.data(self.fad):
            self.h |= CSCT
            if self.job and self.job['what'] != 'file':
                if self.directory(): return 1, out
            else:
                s = make(self.fad)
                self.last = self.filter_(self.cd, s)
                if self.last != NUL: self.parts[self.last].append(s)
        else: self.aud = self.fad
        self.fad += 1
        if self.job and (self.fad > self.hi() or self.job.get('done')):
            self.job, self.h = None, self.h | EFLS
            self.pause()
        elif self.fad <= self.hi(): self.play_on()
        elif self.rep < self.rep_max:
            self.rep = min(self.rep + 1, 14)
            self.fad, self.st, self.told, self.plan = self.lo(), SEEK, True, [(SEEK_PERIODS, PLAY)]
        else:
            self.pause()
            self.h |= PEND
        return 1, out

    def period(self):
        self.h |= SCDQ
        if self.plan:
            n, what = self.plan[0]
            if n > 1: self.plan[0] = (n - 1, what)
            else:
                self.plan.pop(0)
                self.arrive(what)
        elif self.st == SCAN:
            self.fad += -SCAN_STEP if self.back else SCAN_STEP
            if not self.in_range():
                self.fad = min(self.disc.leadout, max(150, self.lo() if self.back else self.hi() + 1))
                self.pause()
                self.h |= PEND
        return OK, ''

    def second(self, n):
        for _ in range(n):
            if self.st == PAUSE and not self.full:
                self.idle += 1
                if self.idle >= self.standby: self.st = STANDBY
        return OK, ''

    # ---- Commands
    def init(self, flags, standby, _ecc, retry):
        if flags & 0x81 == 1:
            self.break_off()
            self.files = None
            self.defaults()
            self.full = False
            if self.disc and self.lid is None and (self.st not in (PAUSE, STANDBY, ERROR)): self.begin(('init',))
            self.h |= ESEL
            return OK, ''
        if not flags & 0x80: self.flags = flags
        if standby != 0xFFFF: self.standby = standby or 180
        if retry != 0xFF: self.retry = retry
        return self.drive('init'), ''

    def open(self):
        if self.st != OPEN: self.break_off()
        if self.st != OPEN: self.st, self.lid, self.later, self.plan, self.full = BUSY, 'open', None, [], False
        return OK, ''

    def play(self, k1, v1, k2, v2, mode):
        a = self.kinds[0] if k1 == NOCHG else k1
        b = self.kinds[1] if k2 == NOCHG else k2
        if {a, b} == {FAD, TNO}: return REJECT, ''
        return self.drive('play', (k1, v1), (k2, v2), mode), ''

    def seek(self, k, v): return self.drive('seek', (k, v)), ''
    def scan(self, back): return self.drive('scan', back), ''

    def own_input(self, i):
        if i == NUL: return
        if self.cd == i: self.cd = NUL
        for q in self.filters:
            if q.no == i: q.no = NUL

    def setcd(self, i):
        if i >= 24 and i != NUL: return REJECT, ''
        self.own_input(i)
        self.cd = i
        return self.set_(), ''

    def set_(self): self.h |= ESEL; return OK

    def range_(self, i, a, n):
        if i >= 24: return REJECT, ''
        self.filters[i].fad, self.filters[i].num = a, n
        return self.set_(), ''

    def subh(self, i, *s):
        if i >= 24: return REJECT, ''
        self.filters[i].sub = s
        return self.set_(), ''

    def mode(self, i, m):
        if i >= 24: return REJECT, ''
        q = self.filters[i]
        if m & 0x80: self.filters[i] = Filter(q.yes, q.no)
        else: q.mode = m & 0x5F
        return self.set_(), ''

    def con(self, i, which, yes, no):
        bad = lambda n: n >= 24 and n != NUL
        if i >= 24 or (which & 1 and bad(yes)) or (which & 2 and bad(no)): return REJECT, ''
        if which & 1: self.filters[i].yes = yes
        if which & 2:
            self.own_input(no)
            self.filters[i].no = no
        return self.set_(), ''

    def filter(self, i):
        if i >= 24: return REJECT, '0 0 0 0 0 0 0 0 0 0 0'
        q = self.filters[i]
        return OK, ' '.join(map(str, (q.fad, q.num, *q.sub, q.mode, q.yes, q.no)))

    def resetsel(self, flags, p):
        if not flags:
            if p >= 24: return REJECT, ''
            self.parts[p] = []
        if flags & 4: self.parts = [[] for _ in range(24)]
        for i, q in enumerate(self.filters):
            if flags & 0x10: q.fad, q.num, q.sub, q.mode = 0, 0, (0,) * 6, 0
            if flags & 0x40: q.yes = i
            if flags & 0xA0: q.no = NUL
        if flags & 0x20: self.cd = NUL
        self.room()
        return self.set_(), ''

    def calc(self, p, pos, num):
        r, w = self.pick(p, pos, num)
        if r == OK:
            self.size = sum(self.words(self.parts[p][i])[1] for i in w)
            self.set_()
        return r, ''

    def info(self, p, pos):
        r, w = self.pick(p, pos, 1)
        return r, '' if r else ' '.join(map(str, (self.parts[p][w[0]].fad, *self.parts[p][w[0]].sub)))

    def search(self, p, pos, fad):
        r, w = self.pick(p, pos, END)
        if r == OK:
            hits = [i for i in w if self.parts[p][i].fad <= fad]
            best = max(hits, key=lambda i: self.parts[p][i].fad, default=None)
            self.search_ = (p, END, 0) if best is None else (p, best, self.parts[p][best].fad)
            self.set_()
        return r, '%d %d %d' % self.search_

    def len_(self, g, p):
        if (g > 3 and g != 255) or (p > 3 and p != 255): return REJECT, ''
        if g != 255: self.len[0] = g
        if p != 255: self.len[1] = p
        return self.set_(), ''

    def get(self, p, pos, num, delete):
        r, w = self.pick(p, pos, num)
        if r: return r, ''
        if self.xfer: return WAIT, ''
        secs = [self.parts[p][i] for i in w]
        self.xfer = dict(put=False, n=len(secs), secs=secs, pieces=[(s.name, *self.words(s)) for s in secs])
        if delete: del self.parts[p][w.start:w.stop]
        self.h |= DRDY
        return OK, ''

    def put(self, i, num, secs):
        if i >= 24 or not 0 < num <= 200: return REJECT, ''
        if self.xfer: return WAIT, ''
        if num > self.free(): return WAIT, ''   # 8.2.7 7.5
        k = self.len[1]
        self.xfer = dict(put=True, n=num, to=i, secs=secs(k),
                         pieces=[(s.name, {0: 24, 1: 16, 2: 12, 3: 0}[k], WORDS[k]) for s in secs(k)])
        self.h |= DRDY
        return OK, ''

    def end(self, words):
        x, self.xfer = self.xfer, None
        if not x: return -1, ''
        if x['put']:
            for s in x['secs']:
                p = self.filter_(x['to'], s)
                if p != NUL: self.parts[p].append(s)
        self.h |= EHST
        self.room()
        return min(words, sum(w for _, _, w in x['pieces'])), ''.join('%d:%d:%d ' % t for t in x['pieces'])

    def del_(self, p, pos, num):
        r, w = self.pick(p, pos, num)
        if r == OK:
            del self.parts[p][w.start:w.stop]
            self.h |= EHST
            self.room()
        return r, ''

    def copy(self, p, pos, num, to, move):
        r, w = self.pick(p, pos, num)
        if r: return r, ''
        if to >= 24: return REJECT, ''
        if not move and len(w) > self.free(): return WAIT, ''   # 8.2.7 7.6
        secs = [self.parts[p][i] for i in w]
        if move: del self.parts[p][w.start:w.stop]
        for s in secs:
            t = self.filter_(to, s)
            if t == NUL: continue
            self.parts[t].append(s if move else replace(s))
        self.h |= ECPY
        self.room()
        return OK, ''

    # ---- 6, 8.2.8: files. A file is (FAD, bytes, unit, gap, file number, attributes)
    def break_off(self):
        if not self.job: return
        if self.job['what'] in ('volume', 'directory'): self.files = None
        self.job, self.h = None, self.h | EFLS

    @staticmethod
    def one_record(b):
        """ECMA-119 9.1, and CD-ROM XA's system use after the name"""
        big = lambda i: int.from_bytes(b[i:i + 4], 'big')
        use = b[33 + b[32] + (b[32] + 1) % 2:]
        fn, atr = 0, b[25] & 2
        if len(use) >= 14 and use[6:8] == b'XA': fn, atr = use[8], atr | use[4] & 0xF8
        return big(6) + b[1] + 150, big(14), b[26], b[27], fn, atr

    def records(self, fad):
        b, out = self.disc.fs.get(fad, bytes(2048)), []
        while len(b) >= 34 and 34 <= b[0] <= len(b): out.append(self.one_record(b[:b[0]])); b = b[b[0]:]
        return out

    def begin_job(self, what, fad, n, **more):
        self.job = dict(what=what, at=fad, n=n, **more)
        self.begin(('file',))

    def directory(self):
        """The sector at self.fad is a volume descriptor's or a directory's. True: the drive goes elsewhere"""
        j = self.job
        if j['what'] == 'check':
            self.kind = 4 if self.disc.fs.get(self.fad, b'').startswith(b'SEGA SEGASATURN ') else 0
            return False
        if j['what'] == 'volume':
            b = self.disc.fs.get(self.fad, bytes(2048))
            j['done'] = True
            if b[:6] != b'\1CD001': return False
            root = self.one_record(b[156:190])
            n = -(-root[1] // 2048)
            if self.cd != NUL: self.filters[self.cd].fad, self.filters[self.cd].num = root[0], n
            self.begin_job('directory', root[0], n, first=2, got=[])
            return True
        j['got'] += self.records(self.fad)
        more = len(j['got']) > j['first'] + 254
        if more or self.fad == self.hi():
            j['done'] = True
            if len(j['got']) >= 2:
                self.files = dict(two=j['got'][:2], first=j['first'], held=j['got'][j['first']:][:254], end=int(not more))
        return False

    def select(self, i, first, n, fn=None):
        self.own_input(i)
        self.cd, q = i, self.filters[i]
        q.yes, q.no, q.fad, q.num, q.mode = i, NUL, first, n, 0x40
        if fn is not None: q.mode, q.sub = 0x41, (fn, *q.sub[1:])

    def cannot(self, i):
        if i >= 24: return REJECT
        return WAIT if not self.disc or self.lid or self.job else OK

    def file(self, fid):
        f = self.files
        if not f: return None
        if fid < 2: return f['two'][fid]
        return f['held'][fid - f['first']] if 0 <= fid - f['first'] < len(f['held']) else None

    def open_directory(self, i, d, first):
        n = -(-d[1] // 2048)
        self.select(i, d[0], n)
        self.files = None
        if n: self.begin_job('directory', d[0], n, first=first, got=[])
        else: self.h |= EFLS
        return OK, ''

    def chdir(self, i, fid):
        r = self.cannot(i)
        if r: return r, ''
        if fid == 0xFFFFFF:
            self.select(i, 166, 1)
            self.files = None
            if self.disc.data(166): self.begin_job('volume', 166, 1)
            else: self.h |= EFLS
            return OK, ''
        d = self.file(fid)
        if not d or not (d[5] & 0x80 if d[5] & 0xF8 else d[5] & 2): return REJECT, ''
        return self.open_directory(i, d, 2)

    def rddir(self, i, fid):
        r = self.cannot(i)
        if r or not self.files or fid == 0xFFFFFF: return r or REJECT, ''
        return self.open_directory(i, self.files['two'][0], max(fid, 2))

    def scope(self):
        if self.job and self.job['what'] in ('volume', 'directory'): return WAIT, ''
        f = self.files
        return (OK, f"{f['first']} {len(f['held'])} {f['end']}") if f else (REJECT, '')

    def finfo(self, fid):
        if self.job and self.job['what'] in ('volume', 'directory'): return WAIT, ''
        l = (self.files['held'] if self.files else []) if fid == 0xFFFFFF else [f for f in [self.file(fid)] if f]
        return OK if l else REJECT, ''.join('%08x%08x%02x%02x%02x%02x' % f for f in l)

    def rdfile(self, i, fid, offset):
        r = self.cannot(i)
        f = self.file(fid)
        if r or not f: return r or REJECT, ''
        fad, size, unit, gap, fn, _ = f
        where = [s + s // unit * gap if unit and gap else s for s in (offset, -(-size // 2048) - 1)]
        if size == 0 == offset: where = [0, -1]
        elif offset >= -(-size // 2048): return REJECT, ''
        first, n = fad + where[0], where[1] - where[0] + 1
        self.select(i, first, n, fn)
        if n: self.begin_job('file', first, n)
        else: self.h |= EFLS
        return OK, ''

    def abort(self):
        if self.job: self.break_off(); self.begin(('init',))
        self.h |= EFLS
        return OK, ''

    # ---- Commands E0, E1 (doc/SS_CD_COMMANDS.md)
    def check(self):
        if self.job or (not self.disc and self.st not in (OPEN, NODISC) and not self.lid): return WAIT, ''
        self.kind = 0
        if self.disc and not self.lid and self.disc.data(150): self.begin_job('check', 150, 1)
        else: self.h |= EFLS
        return OK, ''

    def checked(self): return OK, str(self.kind)

    # ---- 7.2.3 (TOC), 7.2.4 (report), 7.2.5 (subcode Q)
    def toc(self):
        d = self.disc
        if not d:                               # 8.2.1 1.5, 1.6
            return (OK, 'ffffffff ffffffff') if self.st in (OPEN, NODISC) or self.lid else (WAIT, '')
        t = {n - 1: c << 24 | i[1] for n, c, i in d.tracks}
        c1, c2 = d.by[d.first][0] << 24, d.by[d.last][0] << 24
        t.update({99: c1 | d.first << 16, 100: c2 | d.last << 16, 101: c2 | d.leadout})
        return OK, ''.join('%d=%08x ' % x for x in sorted(t.items())) + '%08x %08x' % (1 << 24 | d.leadout, d.first << 24 | 150)

    def report(self):
        if self.disc is None or self.st == ERROR or self.home: return self.st, 255, 255, 255, 255, 0xFFFFFF
        c, t, x = self.disc.place(self.fad)
        rom = c & 0x40 and self.st not in (SEEK, SCAN)
        return self.st, self.rep | (0x80 if rom else 0), c, t, x, self.fad

    def audio(self): return OK, str(self.aud)       # The last sector played

    def subq(self):
        _, _, c, t, x, a = self.report()
        rel = 0xFFFFFF
        if t != 255: rel = abs(a - (self.disc.leadout if t == 0xAA else self.disc.by[t][1][1]))
        return OK, '%02x%02x%02x%06x00%06x' % (c, t, x, rel, a)

    def state(self):
        s, fr, c, t, x, a = self.report()
        out = f'h{self.h:x} s{s} {fr:02x} {c:02x} {t} {x} {a} free{self.free()} cd{self.cd} last{self.last} size{self.size}'
        for i, p in enumerate(self.parts):
            if p: out += f' |{i}:' + ''.join(f'{s.name},' for s in p)
        return out
