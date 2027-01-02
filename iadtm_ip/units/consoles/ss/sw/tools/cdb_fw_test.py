#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The Saturn CD block's firmware (cdblock/fw.c with CDB_TEST) on the simulated processor and
sector buffer, with our test disc (Saturn Gate 10 step 4).

usage: cdb_fw_test.py SIM HEX IMAGE OUTDIR [plusargs]

SIM is ss_qk7_cdcpu_tb, IMAGE the test disc made by ss_disc_image.py. Commands go in by hand
(cdblock/fw_test.h); what comes back is compared with the image itself: which sectors are in the
buffer, a CRC of every sector's data as the host would get it, and the CD audio sample for sample.
The host_ groups give the commands as the SH-2 does (step 5), in CR1-CR4 on ss_cdblock's bus, and
move the data through its port: every command of doc/SS_CD_COMMANDS.md, with the response written
out here from there and from ST-162.
The groups run at the same time.
"""
import concurrent.futures, pathlib, re, struct, subprocess, sys, zlib

DFL, FAD, TNO, NOCHG = range(4)
PAUSE, STANDBY, PLAY, SEEK, OPEN, NODISC, RETRY, ERROR = 1, 2, 3, 4, 6, 7, 8, 9
CMOK, DRDY, CSCT, BFUL, PEND, DCHG, ESEL, EHST, ECPY, EFLS, SCDQ, MPED = (1 << i for i in range(12))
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
        self.slow = 0, ''                        # Clocks the slowest response took
        self.told = set()                       # The host's commands so far

    def do(self, *a):
        line = ' '.join(map(str, a))
        self.p.stdin.write(line + '\n'); self.p.stdin.flush()
        o = self.p.stdout.readline()
        if line[0] == '!': return
        m = re.match(r'(\w+) (-?\d+) \[(.*?)\] h([0-9a-f]+) s(\d+) (\w\w) (\w\w) (\d+) (\d+) (\d+) free(\d+) cd(\d+) last(\d+) size(\d+)(.*)', o)
        if not m: raise SystemExit(f'{self.name}: after "{line}": {o[:300]!r}')
        self.r, self.x, self.h, self.st = int(m[2]), m[3], int(m[4], 16), int(m[5])
        self.report = (self.st, int(m[6], 16), int(m[7], 16), int(m[8]), int(m[9]), int(m[10]))
        self.fad, self.free, self.last = int(m[10]), int(m[11]), int(m[13])
        self.parts = {int(p): [int(v) for v in l.split(',') if v] for p, l in re.findall(r'\|(\d+):([\d,]*)', m[15])}
        return self.r

    # ---- As the host
    def host(self, *a):
        self.p.stdin.write('!' + ' '.join(map(str, a)) + '\n'); self.p.stdin.flush()
        return self.p.stdout.readline().strip()

    def hirq(self): self.host('hirq', 0)        # All causes cleared

    def cr(self, what, cmd, want, causes=0):
        """The command's bytes, the response's (hex, spaces as one likes; ? anything) and the causes
        that come with it, all others cleared before"""
        b = bytes.fromhex(cmd).ljust(8, b'\0')
        self.told.add(b[0])
        self.hirq()
        resp, h, t = self.host('cr', *(b[i:i + 2].hex() for i in (0, 2, 4, 6))).split()
        self.slow = max(self.slow, (int(t), what))
        self.h = int(h, 16)
        self.resp = bytes.fromhex(resp)
        want = want.replace(' ', '').lower()
        self.ck(f'{what}: response', ''.join('?' if w == '?' else g for g, w in zip(resp, want.ljust(16, '0'))), want.ljust(16, '0'))
        self.ck(f'{what}: causes', self.h & ~(SCDQ | CSCT | PEND), CMOK | causes)

    def read(self, what, want, how='rdl'):
        """The host gets these bytes"""
        n, crc, *_ = self.host(how, len(want) // 2).split()
        self.ck(f'{what}: data', crc, f'{zlib.crc32(want):08x}')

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


def words(k, n): return b''.join((k * (i + 1) + (i >> 3) & 0xFFFF).to_bytes(2, 'big') for i in range(n))    # The bench's

def host_common(t):
    """Commands 00-06, 20, 75, E0, E1, those refused; the registers"""
    d = t.disc
    t.ck('power on: the signature', t.host('crs')[:16], b'\0CDBLOCK'.hex())
    t.ready(); t.do('run', 60000)
    r = t.host('crs').split(); t.ck('then the periodic report', (r[0], int(r[1], 16) & SCDQ), ('2180410101000096', SCDQ))
    t.hirq(); t.ck('and again', int(t.host('until', '400', 100000), 16) & SCDQ, SCDQ)
    t.ck('mask', t.host('mask', '400'), '0400 1'); t.hirq(); t.ck('no cause, no interrupt', t.host('mask', '800'), '0800 0'); t.host('mask', 0)
    t.cr('status', '00', '01 80 41 01 01 000096')
    r = t.host('crs').split(); t.ck('the response has been read, but no period has passed or a report came', r[0][2:], '80410101000096')
    t.cr('hardware', '01', '01 00 02 01 00 00 04 00')
    ctl = {n: v >> 24 for n, v in d.track.items()}
    toc = [0xFFFFFFFF] * 102
    for n in d.track: toc[n - 1] = ctl[n] << 24 | d.start(n)
    toc[99:] = ctl[d.first] << 24 | d.first << 16, ctl[d.last] << 24 | d.last << 16, ctl[d.last] << 24 | d.leadout
    toc = b''.join(v.to_bytes(4, 'big') for v in toc)
    for how in 'rd', 'rdl':
        t.cr('TOC', '02', '41 0000CC', DRDY); t.read('TOC', toc, how)
        t.ck('words beyond the end', t.host('rd', 3).split()[2:], ['ffff'] * 3)
        t.cr('a second transfer', '02', '81 80 41 01 01 000096')
        t.cr('end of the TOC', '06', '01 0000CC'); t.cr('no transfer', '06', '01 FFFFFF')
    t.ck('nothing to read', t.host('rdl', 2).split()[2:], ['ffff'] * 2)
    t.cr('TOC cut short', '02', '41 0000CC', DRDY); t.read('TOC cut short', toc[:14], 'rd'); t.cr('7 words', '06', '01 000007')
    t.cr('all sessions', '03 00', '01 000000 01' + f'{d.leadout:06x}'); t.cr('session 1', '03 01', '01 000000 01 000096')
    t.cr('session 2', '03 02', '01 000000 FFFFFFFF')
    t.cr('subcode Q', '20 00', '41 000005', DRDY); t.read('subcode Q', bytes.fromhex('41010100000000000096'), 'rd'); t.cr('its end', '06', '01 000005')
    t.cr('subcode R-W: none', '20 01', '81 80 41 01 01 000096'); t.cr('subcode 2', '20 02', 'FF' * 8)
    for c in 0x13, 0x33, 0x57, 0x68, 0x6F, 0x76, 0x90, 0x93, 0x99, 0xE2, 0xFF: t.cr(f'{c:02x} is refused', f'{c:02x}01020304050607', 'FF' * 8)
    t.cr('stop a file', '75', '01 80 41 01 01 000096', EFLS)
    t.cr('check the MPEG card', 'E0 00 00 01', '01 80 41 01 01 000096', MPED)
    t.cr('its result', 'E1 00 00 01', '01'); t.cr("the disc's: not checked", 'E1', '01')
    t.cr('initialise', '04 00 0005 0000 00 05', '00 80 41 01 01 000096'); t.wait(PAUSE, 0, 'initialised')
    t.cr('a transfer', '02', '41 0000CC', DRDY); t.host('rd', 5)
    t.cr('soft reset', '04 01', '01 80 41 01 01 000096', ESEL); t.ck('the transfer has gone', t.host('rd', 1).split()[2:], ['ffff'])
    t.cr('no transfer now', '06', '01 FFFFFF')
    t.cr('TOC again', '02', '41 0000CC', DRDY); t.read('TOC again', toc); t.cr('its end', '06', '01 0000CC')
    # CDOFF, in the middle of a transfer
    t.cr('TOC', '02', '41 0000CC', DRDY); t.host('rd', 9); t.host('off', 300)
    r = t.host('crs').split(); t.ck('CDOFF: as at power on', (r[0], int(r[1], 16) & ~SCDQ), (b'\0CDBLOCK'.hex(), 0xBE1 & ~SCDQ))
    t.ck('no transfer', t.host('rd', 1).split()[2:], ['ffff']); t.ready()
    t.cr('TOC after it', '02', '41 0000CC', DRDY); t.read('TOC after it', toc); t.cr('its end', '06', '01 0000CC')
    t.cr('open the tray', '05', '00 80 41 01 01 000096'); t.host('card', 0); t.wait(OPEN, 300, 'the card goes')
    t.cr('status', '00', '06 FFFFFFFFFFFFFF'); t.cr('TOC with the tray open', '02', '46 0000CC', DRDY); t.read('all FFh', b'\xFF' * 408); t.cr('its end', '06', '06 0000CC')

def host_drive(t):
    """Commands 10-12, and the data they bring, by the SCU's DMA. A drive command's response has the
    new position already"""
    d = t.disc; t.ready()
    t.cr('connect', '30 000000 03', '01 80 41 01 01 000096', ESEL); t.cr('connected', '31', '01 000000 03')
    t.cr('play', '10 8000C8 00 800006', '00 80 41 01 01 0000C8'); t.wait(PLAY, 20, 'play')
    h = int(t.host('until', f'{CSCT:x}', 200000), 16); t.ck('CSCT', h & CSCT, CSCT)
    h = int(t.host('until', f'{PEND:x}', 800000), 16); t.ck('PEND', h & PEND, PEND)
    t.cr('at the end', '00', '01 80 41 01 01 0000CE'); t.cr('last buffer', '32', '01 000000 03')
    t.cr('get', '61 00 0000 03 00 0006', '41 80 41 01 01 0000CE', DRDY)
    t.read('6 sectors', b''.join(d.raw(a)[16:2064] for a in range(200, 206))); t.cr('its end', '06', '01 001800', EHST)
    t.cr('seek', '11 80012C', '00 80 41 01 01 00012C'); t.do('run', 1); t.wait(PAUSE, 30, 'seek'); t.cr('there', '00', '01 80 41 01 01 00012C')
    a = d.start(2)
    t.cr('seek a track', '11 000201', f'00 00 01 02 01 {a:06x}'); t.do('run', 1); t.wait(PAUSE, 30, 'seek'); t.cr('there', '00', f'01 00 01 02 01 {a:06x}')
    t.cr('play it twice', '10 000201 01 000201', f'00 00 01 02 01 {a:06x}'); t.wait(PLAY, 20, 'audio'); t.do('run', 3 * SECTOR)
    t.cr('the audio goes on', '00', '03 00 01 02 01 ??????')
    t.cr('scan', '12 00', '00 00 01 02 01 ??????'); t.wait(5, 20, 'scan'); t.cr('scan back', '12 01', '00 00 01 02 01 ??????'); t.do('run', 1); t.wait(5, 20, 'back')
    t.cr('pause', '11 FFFFFF', '00 00 01 02 01 ??????'); t.do('run', 1); t.wait(PAUSE, 20, 'pause')
    t.cr('stop', '11 000000', '00 FFFFFFFFFFFFFF'); t.wait(STANDBY, 20, 'stop'); t.cr('no position', '00', '02 FFFFFFFFFFFFFF')
    t.cr('a track and a FAD', '10 000201 00 800004', 'FF' * 8)
    t.cr('no change, all of it', '10 8000A0 00 800003', '00 80 41 01 01 0000A0'); t.wait(PLAY, 20, 'play'); t.wait(PAUSE, 20, 'its end')
    t.cr('once more', '10 8000A0 7F FFFFFF', '00 80 41 01 01 0000A0'); t.do('run', 1); t.wait(PLAY, 20, 'play'); t.wait(PAUSE, 20, 'its end')
    t.do('run', 1); t.ck('both times', t.parts.get(3), [*range(200, 206), 160, 161, 162, 160, 161, 162])
    # Reading on and on while the drive plays, each get as soon as there is a sector
    t.cr('delete', '62 00 0000 03 00 FFFF', '01 80 41 01 01 0000A3', EHST)
    t.cr('play', '10 80012C 00 800028', '00 80 41 01 01 00012C')
    for i in range(300, 340):
        for _ in range(200):
            if int(t.host('cr', 5100, 0, '0300', 0).split()[0][-4:], 16): break
            t.host('run', 3000)
        t.hirq(); t.host('cr', 6300, 0, '0300', 1); t.read(f'sector {i} while playing', d.raw(i)[16:2064]); t.host('cr', '0600', 0, 0, 0)
    t.do('run', 1); t.ck('none left, none late', (t.parts, t.x), ({}, '0'))

def host_select(t):
    """Commands 30-48"""
    rep = '01 80 41 01 01 000096'
    t.ready()
    t.cr('connect', '30 000000 05', rep, ESEL); t.cr('its connection', '31', '01 000000 05'); t.cr('to nothing', '30 000000 FF', rep, ESEL); t.cr('nothing', '31', '01 000000 FF')
    t.cr('no such filter', '30 000000 18', 'FF' * 8); t.cr('last buffer: none', '32', '01 000000 FF')
    t.cr('range', '40 012345 02 06789A', rep, ESEL); t.cr('range read', '41 000000 02', '01 012345 00 06789A'); t.cr("another's", '41 000000 03', '01')
    t.cr('range of 24', '40 012345 18 06789A', 'FF' * 8); t.cr('read of 24', '41 000000 18', 'FF' * 8)
    t.cr('subheader', '42 11 22 33 04 55 66 77', rep, ESEL); t.cr('subheader read', '43 000000 04', '01 11 22 33 00 55 66 77')
    t.cr('mode', '44 5F 0000 04', rep, ESEL); t.cr('mode read', '45 000000 04', '01 5F')
    t.cr('connections', '46 03 06 07 04', rep, ESEL); t.cr('read', '47 000000 04', '01 00 06 07')
    t.cr('only true', '46 01 08 09 04', rep, ESEL); t.cr('read', '47 000000 04', '01 00 08 07'); t.cr('only false', '46 02 0A 0B 04', rep, ESEL); t.cr('read', '47 000000 04', '01 00 08 0B')
    t.cr('to 24', '46 01 18 00 04', 'FF' * 8)
    t.cr('mode, all as at first', '44 80 0000 04', rep, ESEL); t.cr('mode read', '45 000000 04', '01'); t.cr('subheader read', '43 000000 04', '01')
    t.cr('reset the true outputs', '48 40', rep, ESEL); t.cr('read', '47 000000 04', '01 00 04 0B'); t.cr('the false', '48 80', rep, ESEL); t.cr('read', '47 000000 04', '01 00 04 FF')
    t.cr('the ranges', '48 10', rep, ESEL); t.cr('read', '41 000000 02', '01')
    t.cr('partition 24', '48 00 0000 18', 'FF' * 8)
    # They work: FAD 202 and 203 to partition 9, the rest to 10
    t.cr('connect', '30 000000 01', rep, ESEL); t.cr('range', '40 0000CA 01 000002', rep, ESEL); t.cr('mode', '44 40 0000 01', rep, ESEL)
    t.cr('out', '46 03 09 02 01', rep, ESEL); t.cr('out', '46 01 0A 00 02', rep, ESEL)
    t.cr('play', '10 8000C8 00 800006', '00 80 41 01 01 0000C8'); t.wait(PLAY, 20, 'play'); t.wait(PAUSE, 20, 'its end')
    t.do('run', 1); t.ck('sorted', t.parts, {9: [202, 203], 10: [200, 201, 204, 205]}); t.cr('last buffer', '32', '01 000000 0A')
    t.cr('reset partition 9', '48 00 0000 09', '01 80 41 01 01 0000CE', ESEL); t.do('run', 1); t.ck('9 is empty', t.parts, {10: [200, 201, 204, 205]})
    t.cr('and all', '48 04', '01 80 41 01 01 0000CE', ESEL); t.do('run', 1); t.ck('empty', t.parts, {})

def host_buffer(t):
    """Commands 50-67, the data both ways"""
    d, rep = t.disc, '01 80 41 01 01 0000CE'
    sec = lambda *a: b''.join(d.raw(x)[16:2064] for x in a)
    t.ready(); t.cr('connect', '30 000000 00', '01 80 41 01 01 000096', ESEL); t.cr('sizes', '50', '01 00 00C8 18 00 00C8')
    t.cr('play', '10 8000C8 00 800006', '00 80 41 01 01 0000C8'); t.wait(PLAY, 20, 'play'); t.wait(PAUSE, 20, 'its end')
    t.cr('sizes', '50', '01 00 00C2 18 00 00C8'); t.cr('sectors', '51 000000 00', '01 00 0000 00 00 0006'); t.cr("another's", '51 000000 01', '01'); t.cr('of 24', '51 000000 18', 'FF' * 8)
    t.cr('calculate', '52 00 0001 00 00 0003', rep, ESEL); t.cr('3 sectors', '53', '01 000C00'); t.cr('to the end', '52 00 0001 00 00 FFFF', rep, ESEL); t.cr('5 sectors', '53', '01 001400')
    t.cr('too many', '52 00 0004 00 00 0003', '81 80 41 01 01 0000CE')
    t.cr('sector', '54 00 0002 00', '01 0000CA 00 00 00 00'); t.cr('the last', '54 00 FFFF 00', '01 0000CD'); t.cr('not there', '54 00 0006 00', '81 80 41 01 01 0000CE')
    t.cr('search', '55 00 0000 00 0000CB', rep, ESEL); t.cr('found', '56', '01 00 0003 00 0000CB'); t.cr('search', '55 00 0002 00 0000C9', rep, ESEL); t.cr('none', '56', '01 00 FFFF 00 000000')
    for n, (a, b) in enumerate(((16, 2064), (16, 2352), (12, 2352), (0, 2352))):
        t.cr(f'length {n}', f'60 {n:02x} FF', rep, ESEL)
        for how in 'rd', 'rdl':
            t.cr('get', '61 00 0001 00 00 0003', '41 80 41 01 01 0000CE', DRDY); t.read(f'length {n}', b''.join(d.raw(x)[a:b] for x in (201, 202, 203)), how)
            t.cr('its end', '06', f'01 {3 * (b - a) // 2:06x}', EHST)
    t.cr('length 4', '60 04 FF', 'FF' * 8); t.cr('length 0', '60 00 00', rep, ESEL)
    # Cut short at odd places, each time the next one right behind it
    for n in 1, 2, 3, 63, 64, 65, 1023, 1024, 1025, 2047:
        t.cr('get', '61 00 0002 00 00 0002', '41 80 41 01 01 0000CE', DRDY); t.read(f'{n} words', sec(202, 203)[:2 * n], 'rd'); t.cr(f'{n} words', '06', f'01 {n:06x}', EHST)
    t.cr('nothing read', '61 00 0000 00 00 0001', '41 80 41 01 01 0000CE', DRDY); t.cr('its end', '06', '01', EHST)
    t.cr('get', '61 00 0000 00 00 0001', '41 80 41 01 01 0000CE', DRDY); t.cr('two at a time', '61 00 0001 00 00 0001', '81 80 41 01 01 0000CE'); t.cr('or a put', '64 000000 01 00 0001', '81 80 41 01 01 0000CE')
    t.read('the first', sec(200)); t.ck('beyond it', t.host('rdl', 4).split()[2:], ['ffff'] * 4); t.cr('counted without them', '06', '01 000400', EHST)
    t.cr('get and delete', '63 00 0001 00 00 0002', '41 80 41 01 01 0000CE', DRDY); t.do('run', 1); t.ck('gone at once', t.parts, {0: [200, 203, 204, 205]}); t.ck('but not their room', t.free, 194)
    t.read('201, 202', sec(201, 202)); t.cr('its end', '06', '01 000800', EHST); t.cr('their room', '50', '01 00 00C4 18 00 00C8')
    t.cr('delete', '62 00 FFFF 00 00 0001', rep, EHST); t.do('run', 1); t.ck('the last', t.parts, {0: [200, 203, 204]}); t.cr('none there', '62 00 0000 05 00 0001', '81 80 41 01 01 0000CE')
    t.cr('copy', '65 07 0001 00 00 0002', rep, ECPY); t.do('run', 1); t.ck('copied', t.parts, {0: [200, 203, 204], 7: [203, 204]}); t.cr('no error', '67', '01')
    t.cr('move', '66 08 0000 00 00 0001', rep, ECPY); t.do('run', 1); t.ck('moved', t.parts, {0: [203, 204], 7: [203, 204], 8: [200]})
    t.cr('get the copy', '61 00 0000 07 00 0002', '41 80 41 01 01 0000CE', DRDY); t.read('the copy', sec(203, 204)); t.cr('its end', '06', '01 000800', EHST)
    # Put: 16 and 32 bits at a time; what is written beyond the end is dropped
    for how, k, n in ('wr', 7, 3), ('wrl', 40503, 2):
        t.cr('put', f'64 000000 0B 00 {n:04x}', '41 80 41 01 01 0000CE', DRDY); t.host(how, n * 1024 + 6, k)
        t.cr('its end', '06', f'01 {n * 1024:06x}', EHST); t.cr('there', '51 000000 0B', f'01 00 0000 00 00 {n:04x}')
        t.cr('get back', f'63 00 0000 0B 00 {n:04x}', '41 80 41 01 01 0000CE', DRDY); t.read('as put', words(k, n * 1024), 'rdl' if how == 'wr' else 'rd'); t.cr('its end', '06', f'01 {n * 1024:06x}', EHST)
    for n in 1, 2, 3, 5, 1023:
        t.cr('put', '64 000000 0B 00 0002', '41 80 41 01 01 0000CE', DRDY); t.host('wr', n, 99); t.cr('cut short', '06', f'01 {n:06x}', EHST)
        t.cr('both there', '51 000000 0B', '01 00 0000 00 00 0002')
        t.cr('get back', '63 00 0000 0B 00 0002', '41 80 41 01 01 0000CE', DRDY); t.read(f'{n} words as put', words(99, n), 'rd'); t.cr('its end', '06', f'01 {n:06x}', EHST)
    t.cr('whole sectors', '60 03 03', rep, ESEL); t.cr('put', '64 000000 0C 00 0002', '41 80 41 01 01 0000CE', DRDY); t.host('wrl', 2352, 12345); t.cr('its end', '06', '01 000930', EHST)
    t.cr('get back', '61 00 0000 0C 00 0002', '41 80 41 01 01 0000CE', DRDY); t.read('as put', words(12345, 2352)); t.cr('its end', '06', '01 000930', EHST)
    t.cr('room for 200?', '64 000000 0B 00 00C8', '81 80 41 01 01 0000CE'); t.cr('201', '64 000000 0B 00 00C9', 'FF' * 8)
    t.cr('get still right', '60 00 00', rep, ESEL); t.cr('get', '61 00 0000 00 00 FFFF', '41 80 41 01 01 0000CE', DRDY); t.read('nothing else changed', sec(203, 204)); t.cr('its end', '06', '01 000800', EHST)


# Every command of the table; the MPEG card's are refused
COMMANDS = {*range(7), 0x10, 0x11, 0x12, 0x20, 0x30, 0x31, 0x32, *range(0x40, 0x49), *range(0x50, 0x57), *range(0x60, 0x68), *range(0x70, 0x76), 0xE0, 0xE1, 0xE2}

def host_files(t):
    """Commands 70-75 (step 6): every file of the test disc, byte for byte as ss_test_disc.py wrote it. The
    CD block gives no names: a directory's files come in their names' order"""
    d = t.disc; t.ready()
    src = pathlib.Path(t.args[2]).parent / 'files'
    rep = lambda fad, st='01': f'{st} 80 41 01 01 {fad:06x}'
    last = [150]
    def job(what, cmd, first):                  # Given, and waited for
        t.cr(what, cmd, rep(first, '00'))
        t.ck(f'{what}: EFLS is clear meanwhile', t.h & EFLS, 0)
        h = int(t.host('until', f'{EFLS:x}', 400 * SECTOR), 16); t.ck(f'{what}: its end', h & EFLS, EFLS)
    root = d.raw(166)[16:2064]; at = int.from_bytes(root[156 + 6:][:4], 'big') + 150
    t.cr('scope before there is one', '72', 'FF' * 8); t.cr('a file', '74 000000 00 000002', 'FF' * 8); t.cr('all files', '73 000000 00 FFFFFF', 'FF' * 8)
    t.cr('the root', '70 000000 00 FFFFFF', rep(166, '00')); t.cr('its scope meanwhile', '72', '80 80 41 01 01 0000A6')
    h = int(t.host('until', f'{EFLS:x}', 400 * SECTOR), 16); t.ck('the root: its end', h & EFLS, EFLS)
    n_files = 0
    def tree(where, me, up):
        nonlocal n_files
        names = sorted(where.iterdir(), key=lambda p: p.name + ('' if p.is_dir() else ';1'))
        t.cr(f'{where.name}: scope', '72', f'01 00 {len(names):04x} 01 000002')
        t.cr('all of it', '73 000000 00 FFFFFF', f'41 {6 * len(names):06x}', DRDY)
        crc = t.host('rdl', 6 * len(names)).split()[1]; t.cr('its end', '06', f'01 {6 * len(names):06x}')
        got = []
        for i in range(len(names)):             # One by one: the same
            t.cr('one', f'73 000000 00 {i + 2:06x}', '41 000006', DRDY)
            got.append(bytes.fromhex(''.join(t.host('rd', 6).split()[2:]))); t.cr('its end', '06', '01 000006')
        t.ck(f'{where.name}: all at once', crc, f'{zlib.crc32(b"".join(got)):08x}')
        for i, who in enumerate((me, up)):
            t.cr('itself, its parent', f'73 000000 00 {i:06x}', '41 000006', DRDY)
            t.read('itself, its parent', who, 'rd'); t.cr('its end', '06', '01 000006')
        for i, (p, g) in enumerate(zip(names, got)):
            fad, size = int.from_bytes(g[:4], 'big'), int.from_bytes(g[4:8], 'big')
            t.ck(f'{p.name}: attributes', g[8:], bytes((0, 0, 0, 2 if p.is_dir() else 0)))
            if p.is_dir(): continue
            b = p.read_bytes(); secs = (len(b) + 2047) // 2048
            t.ck(f'{p.name}: size', size, len(b)); n_files += 1
            if not b: t.cr(p.name, f'74 000000 05 {i + 2:06x}', '01 80 41 01 01 ??????', EFLS)
            else: job(p.name, f'74 000000 05 {i + 2:06x}', fad)
            t.cr('its sectors', '51 000000 05', f'01 000000 00 00 {secs:04x}')
            if b:
                t.cr('get and delete', '63 00 0000 05 00 FFFF', f'41 80 41 01 01 {fad + secs:06x}', DRDY)
                t.read(p.name, b.ljust(2048 * secs, b'\0')); t.cr('its end', '06', f'01 {1024 * secs:06x}', EHST)
        return names, got
    me = lambda g: g[:8] + bytes((0, 0, 0, 2))
    r = at.to_bytes(4, 'big') + root[156 + 14:][:4] + bytes((0, 0, 0, 2))
    names, got = tree(src, r, r)
    k = [p.name for p in names].index('MANY'); many = got[k]
    job('MANY', f'70 000000 00 {k + 2:06x}', int.from_bytes(many[:4], 'big'))
    names2, got2 = tree(src / 'MANY', many, r)
    k2 = [p.name for p in names2].index('DEEP'); deep = got2[k2]
    job('DEEP', f'70 000000 00 {k2 + 2:06x}', int.from_bytes(deep[:4], 'big')); tree(src / 'MANY' / 'DEEP', deep, many)
    t.ck('47 files', n_files, 47)
    job('back up', '70 000000 00 000001', int.from_bytes(many[:4], 'big')); t.cr('MANY again', '72', '01 00 0029 01 000002')
    job('from its 30th', '71 000000 00 00001E', int.from_bytes(many[:4], 'big')); t.cr('12 more', '72', '01 00 000D 01 00001E')
    t.cr('not a directory', '70 000000 00 00001E', 'FF' * 8); t.cr('no longer held', '73 000000 00 00001D', 'FF' * 8)
    # The biggest from its 11th sector on, into a buffer with room for 60; then stopped
    job('the root', '70 000000 00 FFFFFF', 166)
    k = [p.name for p in names].index('BIG.BIN'); b = names[k].read_bytes(); fad = int.from_bytes(got[k][:4], 'big')
    t.do('put', 9, 140, 0); t.do('end', 0); t.do('run', 1)
    t.cr('BIG.BIN', f'74 00000A 05 {k + 2:06x}', rep(fad + 10, '00')); h = int(t.host('until', f'{BFUL:x}', 100 * SECTOR), 16); t.ck('full', h & (BFUL | EFLS), BFUL)
    t.cr('another meanwhile', f'74 000000 05 {k + 2:06x}', f'81 80 41 01 01 {fad + 70:06x}'); t.do('resetsel', 0, 9)
    h = int(t.host('until', f'{EFLS:x}', 200 * SECTOR), 16); t.ck('and to its end', h & EFLS, EFLS)
    want = b[10 * 2048:]; secs = (len(want) + 2047) // 2048
    t.cr('get', '63 00 0000 05 00 FFFF', f'41 80 41 01 01 {fad + 10 + secs:06x}', DRDY); t.read('BIG.BIN from its 11th', want.ljust(2048 * secs, b'\0')); t.cr('its end', '06', f'01 {1024 * secs:06x}', EHST)
    # One before PLAY is seen, 12 in six periods at 2x, and about 2 while the bench's own command is at work
    t.cr('BIG.BIN again', f'74 000000 05 {k + 2:06x}', rep(fad, '00')); t.wait(PLAY, 20, 'BIG.BIN again'); t.do('run', 6 * SECTOR)
    t.cr('stopped', '75', '00 80 41 01 01 ??????', EFLS); t.do('run', 1); t.wait(PAUSE, 5, 'stopped'); t.do('run', 1); n = len(t.parts[5]); t.ck('about 15 sectors', n if not 13 <= n <= 17 else 15, 15)
    t.data('those before it', 5, list(range(fad, fad + n))); t.do('run', 1); t.cr('the files are still held', '72', f'01 00 {len(names):04x} 01 000002')
    t.do('run', 1); t.ck('none late', t.x, '0')
    print(f'  {n_files} files of the test disc, byte for byte')

def host_check(t):
    """Commands E0, E1 (step 7): the test disc is no Saturn disc; a copy whose first sector begins with the system's name is"""
    t.ready()
    def check(want):
        t.cr('connect', '30 000000 00', '01 80 41 01 01 ??????', ESEL)
        t.cr('check the disc', 'E0', '00 80 41 01 01 000096'); t.cr('another meanwhile', 'E0', '80 80 41 01 01 000096'); t.cr('not known yet', 'E1', '00')
        h = int(t.host('until', f'{EFLS:x}', 60 * SECTOR), 16); t.ck('its end', h & EFLS, EFLS)
        t.cr('its result', 'E1', f'01 00 {want:04x}'); t.cr('the MPEG card has none', 'E1 00 00 01', '01')
        t.cr('status', '00', '01 80 41 01 01 000097'); t.cr('nothing stored', '50', '01 00 00C8 18 00 00C8')
    check(0)
    t.end(); first = t.n, t.fails, t.told
    img = f'{t.args[3]}/saturn.img'
    b = bytearray(t.disc.b); b[512 + 16:512 + 32] = b'SEGA SEGASATURN '; pathlib.Path(img).write_bytes(b)
    t.__init__([*t.args[:2], img, *t.args[3:]], t.name)
    t.n, t.fails = first[0], first[1]; t.told |= first[2]
    t.ready(); check(4)
    t.cr('the card goes: open', '05', '00 80 41 01 01 000097'); t.host('card', 0); t.wait(OPEN, 300, 'the card goes')
    t.cr('the tray is open: at once', 'E0', '06 FFFFFFFFFFFFFF', EFLS); t.cr('nothing', 'E1', '06')

def run(a):
    f, args = a
    t = Sim(args, f.__name__)
    if not f(t): t.end()
    return t.name, t.n, t.fails, t.told, t.slow

def main():
    n = bad = 0; slow = 0, ''
    told, only = set(), [a[7:] for a in sys.argv if a.startswith('--only=')]
    if only: sys.argv = [a for a in sys.argv if not a.startswith('--only=')]
    groups = [f for f in (disc, data, full, errors, audio, mixed, host_common, host_drive, host_select, host_buffer, host_files, host_check) if not only or f.__name__ in only]
    with concurrent.futures.ThreadPoolExecutor(6) as ex:
        for name, k, fails, c, sl in ex.map(run, [(f, sys.argv[1:]) for f in groups]):
            print(f'{name}: {k} checks, {len(fails)} failed')
            for f in fails[:6]: print('  FAIL', f)
            n += k; bad += len(fails); told |= c; slow = max(slow, sl)
    if slow[0]: print(f'a response took at most {slow[0]} clocks ({slow[1]})')
    if not only and COMMANDS - told: bad += 1; print('Never given:', ' '.join(f'{c:02x}' for c in sorted(COMMANDS - told)))
    print(f'{"FAIL" if bad else "PASS"}: {n} checks, {bad} failed')
    return bad != 0


if __name__ == '__main__':
    sys.exit(main())
