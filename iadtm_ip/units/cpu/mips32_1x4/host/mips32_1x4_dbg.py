#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""JTAG debug for the mips32_1x4 quad-core complex (HW-017).

Talks to mips32_1x4_debug through its virtual JTAG node (Altera sld_virtual_jtag) with
Quartus quartus_stp and the USB-Blaster. Addresses are physical bus addresses; kseg0 and
kseg1 addresses (0x8000_0000-0xBFFF_FFFF) are accepted and mapped to physical, except
for `run`, whose entry address is what the core jumps to.

    mips32_1x4_dbg.py status                 identity, hold/run state, fetch addresses
    mips32_1x4_dbg.py read ADDR [COUNT]      words (or --size b|h: the whole bus word)
    mips32_1x4_dbg.py write ADDR VALUE...    words at ADDR, ADDR+4, ... (or --size b|h)
    mips32_1x4_dbg.py dump ADDR COUNT FILE   COUNT words to a raw little-endian file
    mips32_1x4_dbg.py load FILE ADDR         a raw binary, or a .hex of 32-bit words (one
                                             per line, $readmemh style), then verify it
    mips32_1x4_dbg.py hold MASK              hold cores in reset (bit n: core n), 0 releases
    mips32_1x4_dbg.py run CORE ENTRY         restart CORE at ENTRY (through crt0's START_PC)
    mips32_1x4_dbg.py selftest               check the command/status encoding offline

Options: --cable/--device pick the JTAG cable and device by substring; --instance the
virtual JTAG node index (default 0); QUARTUS_STP overrides the quartus_stp path.
"""
import argparse, os, subprocess, sys

QUARTUS_STP = os.environ.get('QUARTUS_STP', '/NAS/tools/altera/18.0lite/quartus/bin/quartus_stp')
HERE = os.path.dirname(os.path.abspath(__file__))

NUM_CORES_MAX = 8
CMD_NOP, CMD_READ, CMD_WRITE, CMD_HOLD = 0, 1, 2, 3
KEY = 0xD
SIZES = {'b': 0, 'h': 1, 'w': 2}
ID = 0x4D

IRQC = 0x1FFE0000               # mips32_1x4_irq_ctrl window (physical)
START_PC = IRQC + 0x80
CORE_RUN = IRQC + 0xC0


def width(num_cores):
    return 80 + 32 * num_cores


def command(cmd, size=2, addr=0, data=0):
    """Command bits shifted into the DR (see hdl/mips32_1x4_debug.sv)."""
    return ((data & 0xFFFFFFFF) << 48) | ((addr & 0xFFFFFFFF) << 16) | ((size & 3) << 8) | (KEY << 4) | (cmd & 0xF)


def decode(v):
    """Fields of a captured status word."""
    n = (v >> 12) & 0xF
    return {
        'id': v & 0xFF, 'version': (v >> 8) & 0xF, 'cores': n,
        'busy': (v >> 16) & 1, 'dropped': (v >> 17) & 1, 'seq': (v >> 20) & 0xF,
        'hold': (v >> 24) & 0xFF, 'running': (v >> 32) & 0xFF,
        'rdata': (v >> 48) & 0xFFFFFFFF,
        'fetch': [(v >> (80 + 32 * k)) & 0xFFFFFFFF for k in range(n)],
    }


def phys(addr):
    return addr & 0x1FFFFFFF if 0x80000000 <= addr < 0xC0000000 else addr


class Link:
    """A running quartus_stp scan server (mips32_1x4_dbg.tcl)."""

    def __init__(self, cable='', device='', instance=0, num_cores=4):
        self.w = width(num_cores)
        try:
            self.p = subprocess.Popen(
                [QUARTUS_STP, '-t', os.path.join(HERE, 'mips32_1x4_dbg.tcl'), str(self.w), cable, device, str(instance)],
                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
        except OSError as e:
            sys.exit(f'cannot run quartus_stp ({QUARTUS_STP}): {e.strerror}; set QUARTUS_STP')
        self.log = []
        line = self._line(('READY', 'ERR '))
        if line.startswith('ERR '):
            sys.exit(f'quartus_stp: {line[4:]}')
        self.target = line[6:]

    def _line(self, prefixes):
        while True:
            line = self.p.stdout.readline()
            if not line:
                sys.exit('quartus_stp exited:\n' + ''.join(self.log[-20:]))
            line = line.strip()
            if line.startswith(prefixes):
                return line
            if line.upper().startswith('ERROR'):            # Quartus's own error report
                sys.exit(f'quartus_stp: {line}')
            self.log.append(line + '\n')

    def scans(self, values):
        """Shift each value in turn; returns the captured words."""
        digits = (self.w + 3) // 4
        for v in values:
            self.p.stdin.write(f'S {v:0{digits}x}\n')
        self.p.stdin.flush()
        out = []
        for _ in values:
            line = self._line(('R ', 'ERR '))
            if line.startswith('ERR '):
                sys.exit(f'scan failed: {line[4:]}')
            out.append(int(line[2:], 16))
        return out

    def close(self):
        try:
            self.p.stdin.write('Q\n')
            self.p.stdin.flush()
            self.p.wait(timeout=10)
        except Exception:
            self.p.kill()


class Debug:
    """The mips32_1x4_debug protocol over a Link.

    Commands are pipelined in batches: the capture of each scan confirms the command
    before it (BUSY clear and SEQ one further). A command that is not confirmed (the data
    bus was slow, so the next one was DROPPED) stops the batch; the bench waits for the
    bus, then reissues the rest one at a time. A reissued command may run twice, which
    matters only for registers with side effects (FIFOs, write-1-to-clear).
    """

    BATCH = 8                   # Below SEQ's modulus (16), so a count is never ambiguous

    def __init__(self, link):
        self.link = link
        s = decode(link.scans([command(CMD_NOP)])[0])
        if s['id'] != ID or s['version'] != 1:
            sys.exit(f'no mips32_1x4 debug node (id {s["id"]:#04x}, version {s["version"]}): '
                     f'is the DEBUG_ENABLE image loaded?')
        if width(s['cores']) != link.w:
            sys.exit(f'node reports {s["cores"]} cores; rerun with --cores {s["cores"]}')
        self.cores = s['cores']
        self.seq = self._settle(s)['seq']

    def _settle(self, s=None):
        """NOP scans until no transfer is pending; returns that status."""
        for _ in range(50):
            if s is not None and not s['busy']:
                return s
            s = decode(self.link.scans([command(CMD_NOP)])[0])
        sys.exit('a debug bus transfer never completed: the data bus is stalled')

    def _one(self, c):
        """Issue one command on an idle node and wait for it."""
        self.link.scans([c])
        want = (self.seq + 1) & 0xF
        s = self._settle()
        if s['seq'] != want:
            sys.exit(f'command did not run (seq {s["seq"]}, expected {want}, dropped {s["dropped"]})')
        self.seq = want
        return s

    def issue(self, cmds):
        """Run READ/WRITE/HOLD commands in order; returns the status after each."""
        out = []
        while len(out) < len(cmds):
            batch = cmds[len(out):len(out) + self.BATCH]
            caps = self.link.scans(batch + [command(CMD_NOP)])
            for j in range(len(batch)):
                s = decode(caps[j + 1])
                want = (self.seq + 1) & 0xF
                if s['busy'] or s['seq'] != want:
                    break
                self.seq = want
                out.append(s)
            else:
                continue
            self.seq = self._settle()['seq']           # absorb whatever did complete
            for c in batch[j:]:
                out.append(self._one(c))
        return out

    def status(self):
        self.link.scans([command(CMD_NOP)])                 # samples FETCH[]
        return decode(self.link.scans([command(CMD_NOP)])[0])

    def read(self, addrs, size=2):
        return [s['rdata'] for s in self.issue([command(CMD_READ, size, a) for a in addrs])]

    def write(self, pairs, size=2):
        self.issue([command(CMD_WRITE, size, a, d) for a, d in pairs])

    def hold(self, mask):
        return self.issue([command(CMD_HOLD, 0, mask)])[0]


def show(s):
    print(f"mips32_1x4 debug v{s['version']}, {s['cores']} cores: busy {s['busy']} dropped {s['dropped']} seq {s['seq']}")
    print('core  hold  running  last fetch (physical)')
    for k in range(s['cores']):
        print(f"{k:4d}  {s['hold'] >> k & 1:4d}  {s['running'] >> k & 1:7d}  {s['fetch'][k]:#010x}")


def words_from_file(path):
    if path.endswith('.hex'):
        out = []
        for line in open(path):
            line = line.split('//')[0].strip()
            if line and not line.startswith('@'):
                out += [int(t, 16) for t in line.split()]
        return out
    data = open(path, 'rb').read()
    data += b'\0' * (-len(data) % 4)
    return [int.from_bytes(data[i:i + 4], 'little') for i in range(0, len(data), 4)]


def selftest():
    # The same vectors as hvl/mips32_1x4_debug_tb.sv's encoding check
    assert command(CMD_WRITE, 2, 0x2000, 0xDEADBEEF) == 0xDEADBEEF_00002000_02D2
    assert command(CMD_READ, 0, 0x1FC00003) == 0x00000000_1FC00003_00D1
    assert command(CMD_HOLD, 0, 0x5) == 0x00000000_00000005_00D3
    v = (0x11111111 << 176) | (0x0000200C << 80) | (0xCAFEF00D << 48) | (0x3 << 32) | (0x1 << 24) \
        | (0x5 << 20) | (1 << 17) | (4 << 12) | (1 << 8) | ID
    s = decode(v)
    assert (s['id'], s['version'], s['cores'], s['busy'], s['dropped'], s['seq']) == (ID, 1, 4, 0, 1, 5)
    assert (s['hold'], s['running'], s['rdata']) == (1, 3, 0xCAFEF00D)
    assert s['fetch'] == [0x200C, 0, 0, 0x11111111]
    assert phys(0x80002000) == 0x2000 and phys(0xBFFE00C0) == CORE_RUN and phys(0x1000) == 0x1000
    assert width(4) == 208

    # The batching and its recovery, against a model of the node: a bus transfer
    # completes `lat` scans after the one that started it (0: before the next capture)
    for lat in (0, 1, 3):
        node = FakeNode(lat)
        d = Debug(node)
        pairs = [(0x100 + 4 * i, 0x1000 + i) for i in range(21)]
        d.write(pairs)
        assert all(node.mem[a] == v for a, v in pairs), lat
        assert d.read([a for a, _ in pairs]) == [v for _, v in pairs], lat
        assert d.hold(0x5)['hold'] == 0x5 and node.hold == 0x5, lat
        assert d.read([0x104]) == [0x1001], lat
    print('selftest: PASS')


class FakeNode:
    """mips32_1x4_debug's command and status rules, for selftest (not a link to hardware)."""

    def __init__(self, lat, cores=4):
        self.w, self.lat, self.cores = width(cores), lat, cores
        self.busy = self.dropped = self.seq = self.hold = self.rdata = 0
        self.left, self.op, self.mem = 0, None, {}

    def scans(self, values):
        out = []
        for v in values:
            if self.busy:                               # time passes between scans
                if self.left == 0:
                    c, a, d = self.op
                    if c == CMD_READ:
                        self.rdata = self.mem.get(a, 0)
                    else:
                        self.mem[a] = d
                    self.busy, self.seq = 0, (self.seq + 1) & 0xF
                else:
                    self.left -= 1
            out.append(ID | 1 << 8 | self.cores << 12 | self.busy << 16 | self.dropped << 17
                       | self.seq << 20 | self.hold << 24 | self.rdata << 48)
            c, a, d = v & 0xF, (v >> 16) & 0xFFFFFFFF, (v >> 48) & 0xFFFFFFFF
            if (v >> 4) & 0xF != KEY or c not in (CMD_READ, CMD_WRITE, CMD_HOLD):
                continue
            if self.busy:
                self.dropped = 1
            elif c == CMD_HOLD:
                self.dropped, self.hold, self.seq = 0, a & 0xFF, (self.seq + 1) & 0xF
            else:
                self.dropped, self.busy, self.left, self.op = 0, 1, self.lat, (c, a, d)
        return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--cable', default='', help='JTAG cable name substring (default: the first)')
    ap.add_argument('--device', default='', help='device name substring (default: the first)')
    ap.add_argument('--instance', type=int, default=0, help='virtual JTAG node index (default 0)')
    ap.add_argument('--cores', type=int, default=4, help='NUM_CORES of the image (default 4)')
    ap.add_argument('--size', choices='bhw', default='w', help='read/write size (default w)')
    ap.add_argument('cmd')
    ap.add_argument('args', nargs='*')
    a = ap.parse_intermixed_args()
    num = lambda t: int(t, 0)

    if a.cmd == 'selftest':
        return selftest()

    link = Link(a.cable, a.device, a.instance, a.cores)
    try:
        d = Debug(link)
        size = SIZES[a.size]
        step = 1 << size
        if a.cmd == 'status':
            print(link.target)
            show(d.status())
        elif a.cmd == 'read':
            base, n = phys(num(a.args[0])), num(a.args[1]) if len(a.args) > 1 else 1
            addrs = [base + step * i for i in range(n)]
            for adr, v in zip(addrs, d.read(addrs, size)):
                print(f'{adr:#010x}: {v:08x}')
        elif a.cmd == 'write':
            base = phys(num(a.args[0]))
            d.write([(base + step * i, num(v)) for i, v in enumerate(a.args[1:])], size)
        elif a.cmd == 'dump':
            base, n, path = phys(num(a.args[0])), num(a.args[1]), a.args[2]
            vals = d.read([base + 4 * i for i in range(n)])
            with open(path, 'wb') as f:
                for v in vals:
                    f.write(v.to_bytes(4, 'little'))
            print(f'{n} words from {base:#010x} to {path}')
        elif a.cmd == 'load':
            path, base = a.args[0], phys(num(a.args[1]))
            words = words_from_file(path)
            addrs = [base + 4 * i for i in range(len(words))]
            d.write(list(zip(addrs, words)))
            bad = [(x, w, r) for x, w, r in zip(addrs, words, d.read(addrs)) if w != r]
            for x, w, r in bad[:8]:
                print(f'verify: {x:#010x} wrote {w:08x} read {r:08x}')
            print(f'{len(words)} words to {base:#010x}: {"FAILED" if bad else "verified"}')
            return 1 if bad else 0
        elif a.cmd == 'hold':
            show(d.hold(num(a.args[0])))
        elif a.cmd == 'run':
            core, entry = num(a.args[0]), num(a.args[1])
            if not 0 <= core < d.cores:
                sys.exit(f'core {core} out of range')
            st = d.status()
            mask = st['hold'] | (1 << core)
            d.hold(mask)                                   # stop it
            d.write([(START_PC + 4 * core, entry)])         # crt0 jumps here
            if core:
                (run,) = d.read([CORE_RUN])
                d.write([(CORE_RUN, run | (1 << core))])    # let it out of CORE_RUN's reset
            show(d.hold(mask & ~(1 << core)))               # restart at the boot ROM
        else:
            sys.exit(__doc__)
    finally:
        link.close()


if __name__ == '__main__':
    sys.exit(main())
