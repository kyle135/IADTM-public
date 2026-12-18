#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""DDR2 bring-up through PCIe BAR0 (gx75_bar0_regs -> gx75_ddr2_controller).

    gx75_ddr2.py state                      init / PLL / phase / counters
    gx75_ddr2.py run [rank bank row]        one calibration run, capture history decoded
    gx75_ddr2.py sweep [rank bank row]      runs at all 64 capture phases; per-lane slots
    gx75_ddr2.py setcal <phase> <slots>     set phase and per-lane slots (hex, lane 0 = LSN)
    gx75_ddr2.py rd <addr>                  read one 64-bit beat
    gx75_ddr2.py wr <addr> <data> [be]      write one 64-bit beat (byte enables, default FF)
    gx75_ddr2.py mrs <ba> <a>               mode-register write (both ranks)
    gx75_ddr2.py reinit                     rerun the DRAM initialization
    gx75_ddr2.py geometry                   find rows, columns, banks, ranks by aliasing
    gx75_ddr2.py memtest <base> <bytes>     address/data test over a region (slow: per beat)
    gx75_ddr2.py window <base> <bytes>      bulk write/read through BAR2 (1 GiB map), timed
    gx75_ddr2.py pages                      check that the four BAR2 pages are distinct

The boot firmware calibrates the capture phase and then owns phase and
configuration (state shows "cpu"); run, sweep and setcal first take control
back for the host (BAR0 0x2028 [16]) until the FPGA reloads.

Addresses are byte addresses: [4:3] beat, [12:3] column, [15:13] bank,
[29:16] row, [30] rank. Settings persist in the FPGA until it is reloaded.
BAR2 (window, pages) uses the module's 1 GiB map instead: [14:13] bank,
[28:15] row, [29] rank, with [29:28] from the page register. The page register
is BAR2's top 64-bit word (offset 0x0FFF_FFF8), so a page change is ordered with
the BAR2 accesses around it; that word of each page is not DDR2. BAR0 0x2030
shows the page, read-only.
"""
import os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gx75_pcie import open_bar0, rd, wr  # noqa: E402

OP_CTL, OP_WDATA, CFG, PHASE, DOORBELL, STATE = 0x2000, 0x2008, 0x2010, 0x2018, 0x2020, 0x2028
PAGE = 0x2030                 # read-only mirror of the page register
WINDOW = 1 << 28
PAGE_REG = WINDOW - 8         # the page register, in BAR2
STATUS = 0x2100
BASES = (0xA5, 0x5A, 0xF0, 0x0F)

m = open_bar0()


def status_word(k):
    return rd(m, STATUS + 8 * k)


def status_bits(lo, w):
    v = 0
    for k in range(lo // 64, (lo + w - 1) // 64 + 1):
        v |= status_word(k) << (64 * k)
    return (v >> lo) & ((1 << w) - 1)


def state():
    s = rd(m, STATE)
    return {'init': s & 1, 'locked': s >> 1 & 1, 'busy': s >> 2 & 1, 'cpu': s >> 3 & 1,
            'phase': s >> 8 & 63, 'take': s >> 16 & 1, 'events': rd(m, DOORBELL) & 0xFF}


def host_take():
    """Make the host's phase and configuration registers apply (the CPU's otherwise)."""
    if state()['cpu']:
        print('taking DDR2 calibration control from the CPU', file=sys.stderr)
        wr(m, STATE, 1 << 16)


def wait_event(before, timeout=1.0):
    t = time.time()
    while (rd(m, DOORBELL) & 0xFF) == before:
        if time.time() - t > timeout:
            raise TimeoutError('DDR2 controller did not finish (initialization not done?)')


def set_phase(p):
    host_take()
    wr(m, PHASE, p & 63)
    t = time.time()
    while True:
        s = state()
        if s['phase'] == (p & 63) and not s['busy']:
            return
        if time.time() - t > 2:
            raise TimeoutError(f"phase stuck at {s['phase']} (target {p})")


def cfg_value(slots, rank=0, bank=0, row=0):
    return (slots & 0xFFFFFFFF) | (row & 0x3FFF) << 32 | (bank & 7) << 46 | (rank & 1) << 49


def get_cfg():
    return rd(m, CFG)


def run(rank=0, bank=0, row=0):
    host_take()
    slots = get_cfg() & 0xFFFFFFFF
    wr(m, CFG, cfg_value(slots, rank, bank, row))
    ev = rd(m, DOORBELL) & 0xFF
    wr(m, DOORBELL, 1)
    wait_event(ev)
    return [status_word(s) for s in range(16)]


def expected(row):
    return [[(b ^ ((row & 31) << 3) ^ lane) & 0xFF for lane in range(8)] for b in BASES]


def lane_slots(hist, row):
    """For each lane, the slots s where history slots s..s+3 hold beats 0..3."""
    exp = expected(row)
    res = []
    for lane in range(8):
        got = [(hist[s] >> (8 * lane)) & 0xFF for s in range(16)]
        res.append([s for s in range(13) if all(got[s + b] == exp[b][lane] for b in range(4))])
    return res


def op(ctl, wdata=0):
    wr(m, OP_WDATA, wdata)
    wr(m, OP_CTL, ctl)
    ev = rd(m, DOORBELL) & 0xFF
    wr(m, DOORBELL, 2)
    wait_event(ev)


def read_beat(addr):
    op(addr & 0x7FFFFFFF)
    return status_bits(1536, 64)


def write_beat(addr, data, be=0xFF):
    op((addr & 0x7FFFFFFF) | 1 << 32 | (be & 0xFF) << 40, data)


def cmd_state():
    s = state()
    print(f"init={s['init']} pll_locked={s['locked']} phase={s['phase']} busy={s['busy']} "
          f"events={s['events']} control={'cpu' if s['cpu'] else 'host'}")
    print(f"signature {status_bits(1072, 16):04x}  state {status_bits(1028, 4)}  runs {status_bits(1032, 8)}  "
          f"refreshes {status_bits(1040, 16)}  ops {status_bits(1056, 16)}")
    print(f"cfg {get_cfg():016x}" + ('  (host register; the CPU\'s values apply)' if s['cpu'] else ''))


def cmd_run(args):
    rank, bank, row = (int(a, 0) for a in (args + ['0', '0', '0'])[:3])
    hist = run(rank, bank, row)
    exp = expected(row)
    print(f"phase {state()['phase']}  expected beats (lane 7..0): " +
          ' '.join(''.join(f'{exp[b][l]:02x}' for l in range(7, -1, -1)) for b in range(4)))
    for s in range(16):
        print(f"  slot {s:2d}  {hist[s]:016x}")
    for lane, sl in enumerate(lane_slots(hist, row)):
        print(f"  lane {lane}: beats at slot {sl if sl else 'none'}")


def cmd_sweep(args):
    rank, bank, row = (int(a, 0) for a in (args + ['0', '0', '0'])[:3])
    table = []
    for p in range(64):
        set_phase(p)
        table.append(lane_slots(run(rank, bank, row), row))
    print('phase  ' + ' '.join(f'L{l}' for l in range(8)))
    for p, row_res in enumerate(table):
        print(f'  {p:2d}   ' + ' '.join(f'{sl[0]:2d}' if len(sl) == 1 else (' ?' if sl else ' .')
                                       for sl in row_res))
    # Choose the middle of the longest run of phases where every lane reads at
    # one slot and the slots stay the same (a slot change is the capture freeze
    # crossing clock domains, not an edge of the data eye; avoid sitting on it).
    key = [tuple(sl[0] for sl in r) if all(len(sl) == 1 for sl in r) else None for r in table]
    best, start = (0, 0), None
    for p in range(128):
        k = key[p % 64]
        if k is not None and start is not None and k == key[start % 64] and p - start < 64:
            pass
        elif k is not None:
            start = p
        else:
            start = None
        if start is not None and p - start + 1 > best[0]:
            best = (p - start + 1, start)
    if best[0] == 0:
        print('No phase reads every lane correctly.')
        return
    length = min(best[0], 64)
    mid = (best[1] + length // 2) % 64
    slots = [table[mid][l][0] for l in range(8)]
    sv = sum(s << (4 * l) for l, s in enumerate(slots))
    print(f'Window {length} steps ({length * 104} ps) from phase {best[1] % 64}; '
          f'centre {mid}, slots {slots} (0x{sv:08x})')
    set_phase(mid)
    wr(m, CFG, cfg_value(sv, rank, bank, row))
    print('Applied.')


def cmd_geometry():
    """Write a distinct tag at each address bit boundary and see which ones alias."""
    def a(rank=0, bank=0, row=0, col=0):
        return rank << 30 | row << 16 | bank << 13 | col << 3
    probes = [('base', a())]
    probes += [(f'col bit {b}', a(col=1 << b)) for b in range(2, 10)]
    probes += [(f'bank bit {b}', a(bank=1 << b)) for b in range(3)]
    probes += [(f'row bit {b}', a(row=1 << b)) for b in range(14)]
    probes += [('rank 1', a(rank=1))]
    for i, (_, ad) in enumerate(probes):
        write_beat(ad, 0x5EED_0000_0000_0000 | i)
    base_val = read_beat(probes[0][1])
    print(f'base reads {base_val:016x} (expected 5eed000000000000)')
    for i, (name, ad) in enumerate(probes[1:], 1):
        v = read_beat(ad)
        note = 'OK' if v == 0x5EED_0000_0000_0000 | i else (
            'aliases an earlier address' if v >> 48 == 0x5EED else 'no memory / bad read')
        print(f'  {name:12s} @ {ad:08x}: {v:016x}  {note}')
    v = read_beat(probes[0][1])
    print(f'base now {v:016x} ({"unchanged" if v == base_val else "overwritten by an alias"})')


def cmd_memtest(args):
    base, size = int(args[0], 0), int(args[1], 0)
    addrs = range(base & ~7, (base + size) & ~7, 8)
    for a in addrs:
        write_beat(a, (a * 0x9E3779B97F4A7C15) & (2 ** 64 - 1))
    bad = 0
    for a in addrs:
        v = read_beat(a)
        e = (a * 0x9E3779B97F4A7C15) & (2 ** 64 - 1)
        if v != e:
            bad += 1
            if bad <= 10:
                print(f'  {a:08x}: got {v:016x} expected {e:016x} (xor {v ^ e:016x})')
    print(f'{len(addrs)} beats, {bad} bad: {"PASS" if not bad else "FAIL"}')


def open_bar2():
    import mmap as _mmap
    from gx75_pcie import DEV
    fd = os.open(f'{DEV}/resource2', os.O_RDWR | os.O_SYNC)
    return _mmap.mmap(fd, os.fstat(fd).st_size, _mmap.MAP_SHARED, _mmap.PROT_READ | _mmap.PROT_WRITE)


def set_page(w, page):
    """Set the BAR2 page with one 64-bit store into BAR2 (ordered with BAR2's data)."""
    memoryview(w).cast('Q')[PAGE_REG // 8] = page


def get_page(w):
    return memoryview(w).cast('Q')[PAGE_REG // 8] & 3


def to_op_addr(a):
    """1 GiB map -> the operation path's map (BA2 = 0)."""
    return (a >> 29 & 1) << 30 | (a >> 15 & 0x3FFF) << 16 | (a & 0x7FFF)


def pattern(base, n):
    import struct as _st
    return b''.join(_st.pack('<Q', ((base + 8 * i) * 0x9E3779B97F4A7C15) & (2 ** 64 - 1)) for i in range(n // 8))


def cmd_window(args):
    base, size = int(args[0], 0) & ~7, int(args[1], 0) & ~7
    w = open_bar2()
    if len(w) != WINDOW:
        print(f'BAR2 is {len(w)} bytes, expected {WINDOW}')
    page = base >> 28
    if (base + size - 1) >> 28 != page:
        sys.exit('region must stay inside one 256 MiB page')
    off = base & (WINDOW - 1)
    if off + size > PAGE_REG:
        sys.exit('region must end before the page register (the top 8 bytes of each page)')
    set_page(w, page)
    data = pattern(base, size)
    # 64-bit accesses: a bytes slice of the mapping is copied with narrow loads
    # on this uncached BAR (about 8x slower for reads).
    mv = memoryview(w).cast('Q')
    t0 = time.time()
    mv[off // 8:(off + size) // 8] = memoryview(data).cast('Q')
    t1 = time.time()
    words = mv[off // 8:(off + size) // 8].tolist()   # tobytes() also copies narrowly
    t2 = time.time()
    import struct as _st
    back = _st.pack(f'<{len(words)}Q', *words)
    bad = [i for i in range(0, size, 8) if back[i:i + 8] != data[i:i + 8]]
    print(f'write {size / (t1 - t0) / 1e6:.1f} MB/s, read {size / (t2 - t1) / 1e6:.1f} MB/s, '
          f'{len(bad)} bad of {size // 8} beats')
    for i in bad[:8]:
        print(f'  {base + i:08x}: got {back[i:i + 8][::-1].hex()} expected {data[i:i + 8][::-1].hex()}')
    # cross-check a few beats through the operation path
    import random as _r
    for i in _r.Random(1).sample(range(0, size, 8), min(8, size // 8)):
        v = read_beat(to_op_addr(base + i))
        e = int.from_bytes(data[i:i + 8], 'little')
        if v != e:
            print(f'  op-path read {base + i:08x}: {v:016x} expected {e:016x}')
            bad.append(i)
    print('PASS' if not bad else 'FAIL')


def cmd_pages():
    w = open_bar2()
    import struct as _st
    for p in range(4):
        set_page(w, p)
        _st.pack_into('<Q', w, 0x100, 0xFA6E_0000_0000_0000 | p)
    ok = True
    for p in range(4):
        set_page(w, p)
        v = _st.unpack_from('<Q', w, 0x100)[0]
        g, b0 = get_page(w), rd(m, PAGE) & 3
        print(f'  page {p}: {v:016x} (page register {g}, BAR0 0x2030 {b0})')
        ok &= v == 0xFA6E_0000_0000_0000 | p and g == p and b0 == p
    print('PASS' if ok else 'FAIL')


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    c, args = sys.argv[1], sys.argv[2:]
    if c == 'state':
        cmd_state()
    elif c == 'run':
        cmd_run(args)
    elif c == 'sweep':
        cmd_sweep(args)
    elif c == 'setcal':
        set_phase(int(args[0], 0))
        wr(m, CFG, cfg_value(int(args[1], 16)))
    elif c == 'rd':
        print(f'{read_beat(int(args[0], 0)):016x}')
    elif c == 'wr':
        write_beat(int(args[0], 0), int(args[1], 0), int(args[2], 0) if len(args) > 2 else 0xFF)
    elif c == 'mrs':
        op((int(args[0], 0) & 7) << 13 | (int(args[1], 0) & 0x3FFF) << 16 | 1 << 33)
    elif c == 'reinit':
        op(1 << 34)
    elif c == 'geometry':
        cmd_geometry()
    elif c == 'memtest':
        cmd_memtest(args)
    elif c == 'window':
        cmd_window(args)
    elif c == 'pages':
        cmd_pages()
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main()
