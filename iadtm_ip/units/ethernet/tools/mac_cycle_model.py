# Author: Kyle D. Gilsdorf
"""Cycle model of ethernet_mac's TX and MDIO logic (BUG-068), transliterated from the RTL
with nonblocking semantics, checked against independent expectations:
  TX:   wire bytes = preamble, SFD, payload, zero padding to 60 (CRC_EN and TX_PAD),
        FCS (zlib.crc32), tx_en continuous, IFG; an underrun gives the bytes so far plus
        one tx_er byte, and the rest of that frame never appears.
  MDIO: a Clause 22 PHY that samples on MDC rising edges and drives (after a random
        delay) after rising edges; register writes land, reads return its registers,
        no bus contention, mdio_o changes only on MDC falling edges.
"""
import random, sys, zlib

POLY = 0xEDB88320
def crc_byte(c, b):
    c ^= b
    for _ in range(8):
        c = (c >> 1) ^ POLY if c & 1 else c >> 1
    return c

IDLE, PRE, SFD, PAY, FCS, IFG, PAD, DIS = range(8)

class TX:
    def __init__(s, crc_en, pad):
        s.crc_en, s.pad_on = crc_en, crc_en and pad
        s.state = IDLE; s.txd = 0; s.en = 0; s.er = 0; s.pre = 0; s.ifg = 0
        s.crc = 0xFFFFFFFF; s.fcs = 0; s.len = 0
    def tready(s): return s.state in (PAY, DIS)
    def step(s, tvalid, tdata, tlast):
        n = dict(state=s.state, txd=s.txd, en=s.en, er=s.er, pre=s.pre, ifg=s.ifg,
                 crc=s.crc, fcs=s.fcs, len=s.len)
        crc_in = 0 if s.state == PAD else tdata
        crc_next = crc_byte(s.crc, crc_in)
        st = s.state
        if st == IDLE:
            n['en'] = 0; n['er'] = 0
            if tvalid: n.update(state=PRE, pre=0, crc=0xFFFFFFFF, len=0)
        elif st == PRE:
            n['en'] = 1; n['txd'] = 0x55; n['pre'] = (s.pre + 1) & 7
            if s.pre == 6: n['state'] = SFD
        elif st == SFD:
            n['txd'] = 0xD5; n['state'] = PAY
        elif st == PAY:
            if tvalid:
                n['txd'] = tdata
                if s.crc_en: n['crc'] = crc_next
                if s.len != 63: n['len'] = s.len + 1
                if tlast:
                    n['fcs'] = 0; n['ifg'] = 0
                    if s.pad_on and s.len < 59: n['state'] = PAD
                    else: n['state'] = FCS if s.crc_en else IFG
            else:
                n['er'] = 1; n['txd'] = 0; n['state'] = DIS
        elif st == PAD:
            n['txd'] = 0; n['crc'] = crc_next; n['len'] = s.len + 1
            if s.len == 59: n['state'] = FCS; n['fcs'] = 0
        elif st == DIS:
            n['en'] = 0; n['er'] = 0
            if tvalid and tlast: n['state'] = IFG; n['ifg'] = 0
        elif st == FCS:
            n['txd'] = (~s.crc >> (8 * s.fcs)) & 0xFF
            n['fcs'] = (s.fcs + 1) & 3
            if s.fcs == 3: n['state'] = IFG; n['ifg'] = 0
        elif st == IFG:
            n['en'] = 0; n['ifg'] = (s.ifg + 1) & 31
            if s.ifg == 11: n['state'] = IDLE
        s.__dict__.update(n)

def fcs_bytes(data):
    c = zlib.crc32(bytes(data)) & 0xFFFFFFFF
    return [c & 0xFF, (c >> 8) & 0xFF, (c >> 16) & 0xFF, c >> 24]

def tx_check(crc_en, pad, nframes, seed):
    rng = random.Random(seed)
    m = TX(crc_en, pad)
    # Build the source schedule: frames with optional underrun after k bytes
    frames = []
    for _ in range(nframes):
        L = rng.choice([1, 2, 58, 59, 60, 61, 63, 64, rng.randint(1, 120)])
        p = [rng.randrange(256) for _ in range(L)]
        under = rng.randint(1, L - 1) if (L > 1 and rng.random() < 0.3) else None
        frames.append((p, under))
    # expected wire frames
    exp = []
    for p, under in frames:
        w = [0x55] * 7 + [0xD5]
        if under is not None:
            exp.append((w + p[:under] + [0], True))      # error byte (txd 0, tx_er)
        else:
            d = list(p)
            if crc_en and pad and len(d) < 60: d += [0] * (60 - len(d))
            exp.append((w + d + (fcs_bytes(d) if crc_en else []), False))
    # source: AXI-Stream, tvalid stays up until each handshake; underrun = tvalid low
    # for a few cycles after `under` bytes, then the rest of the frame
    beats = []                                        # (data, last) per frame, with gaps
    src = []
    for p, under in frames:
        for i, b in enumerate(p):
            if under is not None and i == under:
                src.append(('gap', rng.randint(1, 5)))
            src.append(('beat', b, i == len(p) - 1))
        src.append(('gap', rng.randint(0, 3)))
    wire, cur, er_ok, gaps = [], [], True, []
    idle = 0
    si = 0; gap_left = 0
    cyc = 0
    while cyc < 200000:
        # current source output
        tvalid = tdata = tlast = 0
        while si < len(src) and src[si][0] == 'gap' and gap_left == 0:
            gap_left = src[si][1]; si += 1
            if gap_left == 0: continue
        if gap_left > 0:
            pass
        elif si < len(src):
            _, tdata, tlast = src[si]; tvalid = 1
        handshake = tvalid and m.tready()
        # monitor (outputs before the edge)
        if m.en:
            cur.append((m.txd, m.er)); idle = 0
        else:
            if m.er: er_ok = False                  # tx_er without tx_en
            if cur: wire.append(cur); cur = []
            idle += 1
        m.step(tvalid, tdata, tlast)
        if gap_left > 0: gap_left -= 1
        elif handshake: si += 1
        cyc += 1
        if si >= len(src) and m.state == IDLE and not m.en and not cur and cyc > 50: break
    bad = 0
    if len(wire) != len(exp): bad += 1; print(f'  {len(wire)} frames on the wire, expected {len(exp)}')
    for (w, (e, err)) in zip(wire, exp):
        data = [b for b, _ in w]; ers = [i for i, (_, x) in enumerate(w) if x]
        want_er = [len(e) - 1] if err else []
        if data != e or ers != want_er:
            bad += 1
            if bad < 4: print(f'  frame mismatch: len {len(data)} vs {len(e)}, er at {ers} vs {want_er}')
    if not er_ok: bad += 1; print('  tx_er without tx_en')
    return len(exp), bad

# ---------------------------------------------------------------------------------------
class MDIO:
    def __init__(s):
        s.mdc = 0; s.div = 0; s.oe = 0; s.o = 1; s.sync = [1, 1]; s.pend = 0; s.act = 0
        s.rd = 0; s.sh = 0; s.bit = 0; s.rdata = 0
    def busy(s): return s.pend or s.act
    def step(s, start, write, phy, reg, wdata, mdio_i):
        n = dict(s.__dict__); n['sync'] = list(s.sync)
        rise = s.div == 63 and not s.mdc
        fall = s.div == 63 and s.mdc
        n['div'] = (s.div + 1) & 63
        if s.div == 63: n['mdc'] = 1 - s.mdc
        n['sync'] = [mdio_i, s.sync[0]]               # sync[1] <= sync[0], sync[0] <= mdio_i
        if start and not s.pend and not s.act:
            n['pend'] = 1; n['rd'] = 0 if write else 1
            if write: n['sh'] = (0xFFFFFFFF << 32) | (1 << 30) | (1 << 28) | (phy << 23) | (reg << 18) | (2 << 16) | wdata
            else:     n['sh'] = (0xFFFFFFFF << 32) | (1 << 30) | (2 << 28) | (phy << 23) | (reg << 18) | 0x3FFFF
        if rise and s.act and s.rd and s.bit >= 48:
            n['rdata'] = ((s.rdata << 1) | s.sync[1]) & 0xFFFF
        if fall:
            if s.pend:
                n.update(pend=0, act=1, bit=0, o=(s.sh >> 63) & 1, oe=1)
            elif s.act:
                if s.bit == 63: n.update(act=0, oe=0, o=1)
                else:
                    n['bit'] = s.bit + 1
                    n['sh'] = ((s.sh << 1) | 1) & ((1 << 64) - 1)
                    n['o'] = (s.sh >> 62) & 1
                    n['oe'] = 0 if (s.rd and s.bit + 1 >= 46) else 1
        s.__dict__.update(n)

class PHY:
    """Clause 22 PHY at address `addr`: samples MDIO on MDC rising edges; drives the second
    turnaround bit and read data after rising edges, `delay` clocks later."""
    def __init__(s, addr, rng):
        s.addr = addr; s.regs = {r: rng.randrange(1 << 16) for r in range(32)}
        s.bits = []; s.state = 'pre'; s.ones = 0; s.oe = 0; s.o = 1; s.pending = []
        s.rng = rng; s.frames = []; s.errors = 0
    def drive_later(s, cyc, oe, o):
        s.pending.append((cyc + s.rng.randint(1, 20), oe, o))
    def tick(s, cyc):
        for p in [p for p in s.pending if p[0] <= cyc]:
            s.oe, s.o = p[1], p[2]; s.pending.remove(p)
    def on_rise(s, cyc, line):
        if s.state == 'pre':
            if line == 1: s.ones += 1
            elif s.ones >= 32: s.state = 'st'; s.bits = [0]   # first ST bit is 0
            else: s.ones = 0
            return
        s.bits.append(line)
        k = len(s.bits)                 # bits since ST: ST(2) OP(2) PHY(5) REG(5) TA(2) D(16)
        if k == 14:
            st = s.bits[0:2]; op = s.bits[2:4]
            s.phy = int(''.join(map(str, s.bits[4:9])), 2); s.reg = int(''.join(map(str, s.bits[9:14])), 2)
            s.op = 'w' if op == [0, 1] else 'r' if op == [1, 0] else '?'
            if st != [0, 1] or s.op == '?': s.errors += 1
            if s.op == 'r' and s.phy == s.addr:
                # first TA bit: Z (released). Drive the second TA bit 0 after this edge? No:
                # after the rising edge of TA1's slot. This edge sampled REG[0] (bit 45).
                pass
        if k == 15 and s.op == 'r' and s.phy == s.addr:       # sampled TA1 (bit 46)
            s.drive_later(cyc, 1, 0)                          # TA2 = 0
        if k >= 16 and k < 32 and s.op == 'r' and s.phy == s.addr:   # sampled TA2 / D
            s.drive_later(cyc, 1, (s.regs[s.reg] >> (15 - (k - 16))) & 1)
        if k == 32:
            if s.op == 'r' and s.phy == s.addr: s.drive_later(cyc, 0, 1)
            if s.op == 'w':
                if s.bits[14:16] != [1, 0]: s.errors += 1
                if s.phy == s.addr:
                    s.regs[s.reg] = int(''.join(map(str, s.bits[16:32])), 2)
            s.frames.append((s.op, s.phy, s.reg))
            s.state = 'pre'; s.ones = 0

def mdio_check(nops, seed):
    rng = random.Random(seed)
    m = MDIO(); phy = PHY(5, rng); bad = 0; contention = 0; change_at_rise = 0
    shadow = dict(phy.regs)
    cyc = 0
    ops = []
    for _ in range(nops):
        w = rng.random() < 0.5; a = rng.choice([5, 5, 5, 7]); r = rng.randrange(32); d = rng.randrange(1 << 16)
        ops.append((w, a, r, d))
    for (w, a, r, d) in ops:
        # wait a random time, then pulse start for one cycle (and once more while busy)
        for _ in range(rng.randint(0, 300)):
            phy.tick(cyc); line = m.o if m.oe else (phy.o if phy.oe else 1)
            m.step(0, 0, 0, 0, 0, line); cyc += 1
        started = False; c0 = cyc
        while True:
            phy.tick(cyc)
            if m.oe and phy.oe: contention += 1
            line = m.o if m.oe else (phy.o if phy.oe else 1)
            prev = (m.mdc, m.o, m.oe)
            st = 1 if (not started or (cyc - c0) == 3000) else 0       # a start while busy
            wr, aa, rr, dd = (w, a, r, d) if not started else (1, 3, 1, 0xDEAD)
            m.step(st, wr, aa, rr, dd, line)
            started = True
            cyc += 1
            if m.mdc and not prev[0]:
                if (m.o, m.oe) != prev[1:]: change_at_rise += 1
                phy.on_rise(cyc, m.o if m.oe else (phy.o if phy.oe else 1))
            if not m.busy() and cyc - c0 > 2: break
        if w:
            if a == 5: shadow[r] = d
        else:
            exp = shadow[r] if a == 5 else 0xFFFF
            if m.rdata != exp:
                bad += 1
                if bad < 5: print(f'  read phy {a} reg {r}: {m.rdata:04X}, expected {exp:04X}')
    if phy.regs != shadow: bad += 1; print('  PHY registers differ from the writes')
    if len(phy.frames) != nops: bad += 1; print(f'  PHY saw {len(phy.frames)} frames, expected {nops}')
    if phy.errors: bad += 1; print(f'  {phy.errors} malformed frames')
    return nops, bad, contention, change_at_rise

if __name__ == '__main__':
    tot = 0
    for crc_en in (1, 0):
        for pad in (1, 0):
            n, b = tx_check(crc_en, pad, 400, 10 + crc_en * 2 + pad)
            print(f'TX crc_en={crc_en} pad={pad}: {n} frames, {b} bad'); tot += b
    n, b, c, ch = mdio_check(int(sys.argv[1]) if len(sys.argv) > 1 else 60, 3)
    print(f'MDIO: {n} frames, {b} bad, {c} contention cycles, {ch} mdio_o changes at MDC rise')
    tot += b + c + ch
    sys.exit(1 if tot else 0)
