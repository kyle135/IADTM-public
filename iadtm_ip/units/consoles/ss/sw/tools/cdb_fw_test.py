#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The Saturn CD block's firmware (cdblock/fw.c with CDB_TEST) on the simulated processor and
sector buffer, with our test disc (Saturn Gate 10 step 4).

usage: cdb_fw_test.py SIM HEX IMAGE OUTDIR [plusargs]

SIM is ss_qk7_cdcpu_tb, IMAGE the test disc made by ss_disc_image.py. Commands go in by hand
(cdblock/fw_test.h); what comes back is compared with the image itself: which sectors are in the
buffer, a CRC of every sector's data as the host would get it, and the CD audio sample for sample.
The groups run at the same time.
"""
import concurrent.futures, re, struct, subprocess, sys, zlib

DFL, FAD, TNO, NOCHG = range(4)
PAUSE, STANDBY, PLAY, SEEK, OPEN, NODISC, RETRY, ERROR = 1, 2, 3, 4, 6, 7, 8, 9
CSCT, BFUL, PEND, DCHG, EHST, EFLS = 4, 8, 16, 32, 128, 512
SECTOR = 588 * 80                               # Clocks at 1x, in the bench


class Disc:
    def __init__(self, path):
        self.b = open(path, 'rb').read()
        self.first, self.last = self.b[9], self.b[10]
        self.leadout = struct.unpack_from('<I', self.b, 12)[0] + 150
        self.track = {t: struct.unpack_from('<I', self.b, 32 + 4 * (t - 1))[0] for t in range(self.first, self.last + 1)}

    def raw(self, fad): return self.b[512 + 2560 * (fad - 150):][:2352]
    def start(self, t): return (self.track[t] & 0xFFFFFF) + 150


class Sim:
    def __init__(self, args, name):
        self.name, self.n, self.fails, self.args = name, 0, [], args
        self.audio = f'{args[3]}/{name}.pcm'
        self.p = subprocess.Popen([args[0], f'+HEX={args[1]}', f'+IMG={args[2]}', f'+AUDIO={self.audio}', *args[4:]],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.disc = Disc(args[2])

    def do(self, *a):
        line = ' '.join(map(str, a))
        self.p.stdin.write(line + '\n'); self.p.stdin.flush()
        o = self.p.stdout.readline()
        if line[0] == '!': return
        m = re.match(r'(\w+) (-?\d+) \[(.*?)\] h([0-9a-f]+) s(\d+) (\w\w) (\w\w) (\d+) (\d+) (\d+) free(\d+) cd(\d+) last(\d+) err(\d+) size(\d+)(.*)', o)
        if not m: raise SystemExit(f'{self.name}: after "{line}": {o[:300]!r}')
        self.r, self.x, self.h, self.st = int(m[2]), m[3], int(m[4], 16), int(m[5])
        self.report = (self.st, int(m[6], 16), int(m[7], 16), int(m[8]), int(m[9]), int(m[10]))
        self.fad, self.free, self.last = int(m[10]), int(m[11]), int(m[13])
        self.parts = {int(p): [int(v) for v in l.split(',') if v] for p, l in re.findall(r'\|(\d+):([\d,]*)', m[16])}
        return self.r

    def ck(self, what, got, want):
        self.n += 1
        if got != want: self.fails.append(f'{self.name}: {what}: {str(got)[:400]}, not {str(want)[:400]}')

    def wait(self, st, sectors, what):
        self.do('wait', st, sectors * SECTOR + 3_000_000)
        self.ck(f'{what}: status', self.st, st)

    def ready(self): self.wait(PAUSE, 0, 'the disc is found')

    def data(self, what, p, want, length=0):
        """The partition holds these sectors, and the host gets their bytes"""
        self.do('run', 1)
        self.ck(f'{what}: sectors', self.parts.get(p, []), want)
        self.do('len', length, length)
        self.do('get', p, 0, 0xFFFF, 1)
        self.do('end', 0)
        ofs, n = {0: (16, 2048), 1: (16, 2336), 2: (12, 2340), 3: (0, 2352)}[length]
        self.ck(f'{what}: data', self.x.split(), [f'{zlib.crc32(self.disc.raw(s)[ofs:ofs + n])}:{ofs}:{n // 2}' for s in want])

    def end(self):
        self.p.stdin.close()
        rest = self.p.stdout.read()
        self.p.wait()
        self.ck('the memory and the program', re.findall(r'(MEMORY.*|EXCEPTION.*|.*Error.*)', rest), [])
        self.pcm = open(self.audio, 'rb').read()
        return self


def disc(t):
    t.do('run', 1); t.ck('no answer before the disc is looked at', t.st in (0, SEEK, PAUSE), True)
    t.ready(); t.ck('at 150', t.report, (PAUSE, 0x80, 0x41, 1, 1, 150))
    t.ck('memory and flush', t.do('hw'), 0)
    d = t.disc
    t.do('toc')
    w = t.x.split()
    t.ck('tracks', w[:d.last], [f'{i - 1}={(d.track[i] + 150):08x}' for i in range(1, d.last + 1)])
    t.ck('lead-out', w[d.last + 2], f'101={(d.track[d.last] >> 24):02x}{d.leadout:06x}')
    for tr in range(2, d.last + 1):
        t.do('seek', TNO, tr << 8 | 1); t.wait(PAUSE, 0, 'seek'); t.ck('a track', t.report[2:], (1, tr, 1, d.start(tr)))
        t.do('seek', FAD, d.start(tr) - 1); t.wait(PAUSE, 0, 'seek'); t.ck('before it', t.report[2:5], (d.track[tr - 1] >> 24, tr - 1, 1) if tr == 3 else (1, 2, 0))
    # Its clocks: 10 of 60 periods a second for a seek; standby after 3 to 4 s (75 sectors at 1x each)
    p = 75 * SECTOR // 60
    t.do('seek', FAD, 200); t.do('run', 88 * p // 10); t.ck('still seeking', t.st, SEEK); t.do('run', 17 * p // 10); t.ck('there', t.st, PAUSE)
    t.do('init', 0, 4, 255, 255); t.do('run', 205 * SECTOR); t.ck('2.7 s', t.st, PAUSE); t.do('run', 105 * SECTOR); t.ck('4.1 s', t.st, STANDBY)
    t.do('setcd', 3); t.do('play', FAD, 160, FAD, 4, 0); t.wait(PLAY, 40, 'before the change'); t.wait(PAUSE, 10, 'before the change')
    t.do('!card', 0); t.wait(OPEN, 300, 'the card goes'); t.ck('causes', t.h & (DCHG | EFLS), DCHG | EFLS)
    t.do('play', FAD, 170, FAD, 3, 0); t.ck('a command waits', t.st, 0)
    t.do('setcd', 0)
    t.do('!card', 1); t.wait(PLAY, 300, 'and comes'); t.wait(PAUSE, 10, 'played')
    t.data('after the change', 0, [170, 171, 172]); t.data('those of before it', 3, [160, 161, 162, 163])

def data(t):
    t.ready(); t.do('setcd', 3)
    t.do('play', FAD, 166, FAD, 40, 0); t.wait(PLAY, 0, '2x'); t.do('run', 10 * SECTOR)
    t.ck('20 sectors in 10 at 1x', abs(len(t.parts.get(3, [])) - 20) <= 1, True)
    t.wait(PAUSE, 40, '2x'); t.ck('causes', t.h & (CSCT | PEND), CSCT | PEND); t.ck('none late', t.x, '0')
    t.data('2x', 3, list(range(166, 206)))
    t.do('init', 0x10, 0xFFFF, 255, 255); t.do('play', FAD, 300, FAD, 12, 0); t.wait(PLAY, 0, '1x'); t.do('run', 6 * SECTOR)
    t.ck('6 at 1x', abs(len(t.parts.get(3, [])) - 6) <= 1, True)
    t.wait(PAUSE, 12, '1x'); t.data('1x', 3, list(range(300, 312)), 3)
    t.do('init', 0, 0xFFFF, 255, 255)
    # A seek in the middle: nothing of the old place
    t.do('play', FAD, 150, FAD, 100, 0); t.wait(PLAY, 0, ''); t.do('run', 5 * SECTOR + 7777)
    n = len(t.parts.get(3, []))
    t.do('play', FAD, 400, FAD, 5, 0); t.wait(PLAY, 0, ''); t.wait(PAUSE, 5, 'played on')
    t.do('run', 1); a = t.parts[3]
    t.ck('a seek while playing', (a[-5:], a[:-5] == list(range(150, 150 + len(a) - 5)), len(a) - 5 - n <= 4), (list(range(400, 405)), True, True))
    t.data('and its data', 3, a, 1)
    t.do('play', FAD, 160, FAD, 3, 2); t.wait(PLAY, 0, ''); t.wait(PAUSE, 200, 'repeat')
    for _ in range(3):
        if t.fad != 163 or t.report[1] & 15 != 2: t.wait(PAUSE, 50, 'repeat')
    t.data('three times', 3, [160, 161, 162] * 3, 2)

def full(t):
    t.ready(); t.do('setcd', 0); t.do('play', FAD, 150, FAD, 230, 0); t.wait(PLAY, 0, ''); t.wait(PAUSE, 130, 'full')
    t.ck('BFUL', (t.h & BFUL, t.free, t.fad), (BFUL, 0, 350))
    t.do('run', 5 * SECTOR); t.ck('it waits', (t.st, t.fad), (PAUSE, 350))
    t.do('get', 0, 0, 40, 1); t.ck('room at the end only', t.st, PAUSE); t.do('end', 0); t.ck('on by itself', t.st, PLAY)
    t.ck('40 sectors', len(t.x.split()), 40)
    t.wait(PAUSE, 40, 'the rest'); t.data('the rest', 0, list(range(190, 380)))

def errors(t):
    t.ready(); t.do('setcd', 0); t.do('init', 0, 0xFFFF, 255, 2)
    t.do('!bad', 2, 6); t.do('play', FAD, 200, FAD, 20, 0); t.wait(PLAY, 0, ''); t.wait(RETRY, 30, 'a bad sector')
    t.wait(PLAY, 30, 'read again'); t.wait(PAUSE, 30, 'to the end'); t.data('two bad reads', 0, list(range(200, 220)))
    t.do('!bad', 500, 3); t.do('play', FAD, 230, FAD, 20, 0); t.wait(PLAY, 0, ''); t.wait(ERROR, 30, 'too many')
    t.do('run', 1); t.ck('those before it', t.parts.get(0), [230, 231, 232])
    t.do('!bad', 0, 0); t.do('resetsel', 4, 0)
    t.do('play', FAD, 230, FAD, 6, 0); t.wait(PLAY, 0, 'after an error'); t.wait(PAUSE, 10, ''); t.data('after an error', 0, list(range(230, 236)))

def audio(t):
    """Track 2, all of it"""
    t.ready(); t.do('play', TNO, 0x200, TNO, 0x200, 0); t.wait(PLAY, 0, 'audio')
    t.wait(PAUSE, 310, 'track 2'); t.ck('none late, nothing stored', (t.x, t.free), ('0', 200))
    t.do('run', 4 * SECTOR); t.end()
    want = b''.join(t.disc.raw(s) for s in range(t.disc.start(2), t.disc.start(3)))
    a = t.pcm.find(want[4:400]) - 4             # (Its first sample is 0, FFFFh)
    t.ck('it is there', a >= 0, True)
    t.ck('every sample, none lost or doubled', t.pcm[a:a + len(want)] == want, True)
    t.ck('silence before and after', any(t.pcm[:a]) or any(t.pcm[a + len(want):]), False)
    print(f'  audio: {len(want) // 4} samples of track 2 as on the disc')
    return True

def mixed(t):
    """Audio twice with a repeat between, data right after it, audio at the disc's end"""
    d = t.disc
    a, b = d.start(3) + 10, d.leadout - 8
    t.ready(); t.do('setcd', 0)
    t.do('play', FAD, a, FAD, 6, 1); t.wait(PLAY, 0, ''); t.wait(SEEK, 10, 'repeat'); t.wait(PAUSE, 20, 'twice')
    t.do('play', FAD, 170, FAD, 10, 0); t.wait(PLAY, 0, ''); t.wait(PAUSE, 10, 'data')
    t.do('play', FAD, b, DFL, 0, 0); t.wait(PLAY, 0, ''); t.wait(PAUSE, 10, 'the end')
    t.ck('the lead-out', t.report[3:], (0xAA, 1, d.leadout))
    t.do('run', 4 * SECTOR); t.data('data between', 0, list(range(170, 180))); t.end()
    at = 0
    for first, n in ((a, 6), (a, 6), (b, 8)):
        want = b''.join(d.raw(s) for s in range(first, first + n))
        k = t.pcm.find(want, at)
        t.ck(f'{n} sectors from {first}', k >= 0 and not any(t.pcm[at:k]), True)
        at = max(k, 0) + len(want)
    t.ck('silence at the end', any(t.pcm[at:]), False)
    return True


def run(a):
    f, args = a
    t = Sim(args, f.__name__)
    if not f(t): t.end()
    return t.name, t.n, t.fails

def main():
    n = bad = 0
    with concurrent.futures.ThreadPoolExecutor(6) as ex:
        for name, k, fails in ex.map(run, [(f, sys.argv[1:]) for f in (disc, data, full, errors, audio, mixed)]):
            print(f'{name}: {k} checks, {len(fails)} failed')
            for f in fails[:6]: print('  FAIL', f)
            n += k; bad += len(fails)
    print(f'{"FAIL" if bad else "PASS"}: {n} checks, {bad} failed')
    return bad != 0


if __name__ == '__main__':
    sys.exit(main())
