#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Talk to the bring-up image's CPU (mips32_1x2, two cores) through the mailbox (BAR0 0x3000).

    gx75_cpu.py status                 decode the CPU-written mailbox words
    gx75_cpu.py reset                  pulse the CPU reset (BAR0 0x2038)
    gx75_cpu.py hold | run             hold the CPU in reset / let it run
    gx75_cpu.py test <off> <bytes>     firmware DDR2 test in the low 128 MiB window
    gx75_cpu.py load <file.bin> [off]  put a program-RAM image into DDR2 (default
                                       offset 0x0100_0000) and have the loader run it
    gx75_cpu.py core-run <mask>        CORE_RUN = mask | 1 (bit 1 lets core 1 run)
    gx75_cpu.py smp [file.bin]         run the two-core check (sw/fw/out/smp.bin) and
                                       report it; exit status 0 only on a pass
    gx75_cpu.py ipi [file.bin]         IPI ping-pong between the cores through the interrupt
                                       controller (sw/fw/out/ipi.bin); exit 0 only on a pass
    gx75_cpu.py dbell [n] [file.bin]   ring the mailbox doorbell (word 48, hw_irq[0]) n times
                                       (default 1000), each after core 0's handler answered
                                       the last (sw/fw/out/dbell.bin); exit 0 only on a pass

The layout matches sw/fw/src/gx75.h.
"""
import os, struct, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gx75_pcie import open_bar0, rd, wr  # noqa: E402

MBOX, CPU_CTL = 0x3000, 0x2038
PAGE_REG = (1 << 28) - 8       # BAR2's top word: the BAR2 page register
MB_MAGIC, MB_VERSION, MB_HEARTBEAT, MB_STATE = 0, 1, 2, 3
MB_TEST_ERRORS, MB_TEST_ADDR, MB_TEST_GOT, MB_TEST_WORDS, MB_ACK, MB_APP = 4, 5, 6, 7, 8, 16
MB_CAL, MB_CAL_SLOTS, MB_CAL_START = 9, 10, 11
MB_CMD_SEQ, MB_CMD, MB_ARG0, MB_ARG1, MB_ARG2 = 32, 33, 34, 35, 36
CMD_TEST, CMD_LOAD_GO, CMD_CORE_RUN = 1, 2, 3
MB_C1_STATE, MB_C1_HEARTBEAT, MB_C1_ENTRY, MB_C1_ARG = 40, 41, 42, 43
MB_DOORBELL = 48               # a host write rings hw_irq[0]; a CPU write clears it
C1_STATES = {0: 'held in reset (or firmware before 1.2)', 0x43310003: 'idle (park loop)',
             0x43310005: 'running a function'}
STATES = {0: 'none', 1: 'boot', 2: 'DDR2 test', 3: 'idle (loader)', 4: 'loading', 5: 'running program'}
DDR2_LO = 0x0800_0000          # CPU physical base of the low DDR2 window = DDR2 offset 0

m = open_bar0()


def mb(n):
    return rd(m, MBOX + 8 * n) & 0xFFFFFFFF


def mb_set(n, v):
    wr(m, MBOX + 8 * n, v & 0xFFFFFFFF)


def status():
    magic = mb(MB_MAGIC)
    print(f"cpu_run={rd(m, CPU_CTL) & 1}  magic {magic:08x} "
          f"({'firmware running' if magic == 0x47583735 else 'no firmware signature'})  "
          f"version {mb(MB_VERSION):08x}")
    hb0 = mb(MB_HEARTBEAT)
    time.sleep(0.1)
    hb1 = mb(MB_HEARTBEAT)
    print(f"  state {STATES.get(mb(MB_STATE), mb(MB_STATE))}  heartbeat {hb1} "
          f"(+{(hb1 - hb0) & 0xFFFFFFFF} in 0.1 s)  ack {mb(MB_ACK)} / seq {mb(MB_CMD_SEQ)}")
    cal = mb(MB_CAL)
    if not cal >> 16 & 1:
        print('  DDR2 calibration: not run (firmware before 1.1)')
    elif cal >> 17 & 1:
        print('  DDR2 calibration: FAILED, built-in setting in use (phase 46, slot 6)')
    else:
        print(f"  DDR2 calibration: phase {cal & 63}, window {cal >> 8 & 127} steps from phase "
              f"{mb(MB_CAL_START)}, slots {mb(MB_CAL_SLOTS):08x}")
    print(f"  DDR2 test: {mb(MB_TEST_WORDS)} words, {mb(MB_TEST_ERRORS)} errors"
          + (f", first at {mb(MB_TEST_ADDR):08x} read {mb(MB_TEST_GOT):08x}" if mb(MB_TEST_ERRORS) else ''))
    c1 = mb(MB_C1_STATE)
    h0 = mb(MB_C1_HEARTBEAT)
    time.sleep(0.05)
    print(f"  core 1: {C1_STATES.get(c1, f'{c1:08x}')}  heartbeat {mb(MB_C1_HEARTBEAT)} "
          f"(+{(mb(MB_C1_HEARTBEAT) - h0) & 0xFFFFFFFF} in 0.05 s)")
    print('  app words 16-31: ' + ' '.join(f'{mb(MB_APP + i):08x}' for i in range(16)))


def command(cmd, a0=0, a1=0, a2=0, wait=True, timeout=10.0):
    seq = (mb(MB_CMD_SEQ) + 1) & 0xFFFFFFFF
    mb_set(MB_CMD, cmd)
    mb_set(MB_ARG0, a0)
    mb_set(MB_ARG1, a1)
    mb_set(MB_ARG2, a2)
    mb_set(MB_CMD_SEQ, seq)                     # last: the firmware polls this word
    if not wait:
        return
    t = time.time()
    while mb(MB_ACK) != seq:
        if time.time() - t > timeout:
            sys.exit(f'firmware did not acknowledge command {cmd} (state '
                     f'{STATES.get(mb(MB_STATE), mb(MB_STATE))})')
        time.sleep(0.01)


def load(path, off=0x0100_0000):
    img = open(path, 'rb').read()
    img += b'\0' * (-len(img) % 8)
    import mmap
    from gx75_pcie import DEV
    fd = os.open(f'{DEV}/resource2', os.O_RDWR | os.O_SYNC)
    w = mmap.mmap(fd, os.fstat(fd).st_size, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE)
    base = off & 0x0FFFFFFF
    if base + len(img) > PAGE_REG:
        sys.exit('image must end before the page register (the top 8 bytes of each page)')
    words = struct.unpack(f'<{len(img) // 8}Q', img)
    mv = memoryview(w).cast('Q')
    mv[PAGE_REG // 8] = off >> 28               # page change, ordered with the data
    mv[base // 8:base // 8 + len(words)] = memoryview(img).cast('Q')
    back = mv[base // 8:base // 8 + len(words)].tolist()
    if list(words) != back:
        sys.exit('image did not read back from DDR2')
    print(f'{path}: {len(img)} bytes at DDR2 offset {off:#x} (CPU physical {DDR2_LO + off:#x})')
    command(CMD_LOAD_GO, off, len(img), 0x8000_0000)
    print('loader acknowledged; program started at 0x80000000')


SMP_ERRORS = {1: 'PASS', 2: 'core 1 never started', 3: 'core 1 did not finish',
              4: 'LL/SC updates lost', 5: 'coherency: a word read back wrong',
              6: 'EBase.CPUNum not 0 and 1'}


def smp(path):
    mb_set(MB_APP, 0)                           # clear the last run's "SMP1" first
    load(path)
    t = time.time()
    while mb(MB_APP) != 0x534D5031:             # "SMP1"
        if time.time() - t > 60:
            sys.exit(f'smp: no result in 60 s (word 16 {mb(MB_APP):08x})')
        time.sleep(0.05)
    w = [mb(MB_APP + i) for i in range(12)]
    print(f"smp: {SMP_ERRORS.get(w[1], f'error {w[1]}')} in {time.time() - t:.1f} s")
    print(f'  CPUNum: core 0 read {w[3]}, core 1 read {w[2]}')
    print(f'  LL/SC shared counter {w[4]} of {w[5]}; own counts {w[6]} and {w[7]}')
    print(f'  coherency errors: core 0 {w[8]}, core 1 {w[9]}'
          + (f'; first at word {w[10]}, read {w[11]:08x}' if w[8] or w[9] else ''))
    return w[1] == 1


IPI_ERRORS = {1: 'PASS', 2: 'core 1 never started', 3: 'the ping-pong did not finish',
              4: 'an IPI count is wrong', 5: 'wrong messages, spurious entries or messages left pending',
              6: "a core's own loop never ran"}
CPU_HZ = 25_000_000


def ipi(path):
    mb_set(MB_APP, 0)                           # clear the last run's "IPI1" first
    mb_set(MB_APP + 12, 0)                      # N: the default (another program may have left it set)
    load(path)
    t = time.time()
    while mb(MB_APP) != 0x49504931:             # "IPI1"
        if time.time() - t > 60:
            sys.exit(f'ipi: no result in 60 s (word 16 {mb(MB_APP):08x})')
        time.sleep(0.05)
    w = [mb(MB_APP + i) for i in range(12)]
    print(f"ipi: {IPI_ERRORS.get(w[1], f'error {w[1]}')} in {time.time() - t:.1f} s")
    print(f'  IPIs taken: core 0 {w[2]}, core 1 {w[3]} of {w[11]}; messages seen {w[4]:#x} and {w[5]:#x}')
    print(f'  spurious entries {w[6]}, left pending {w[7]:#x}')
    if w[3]:
        print(f'  {w[8]} clocks for {w[2] + w[3]} IPIs: {w[8] / (w[2] + w[3]):.0f} clocks '
              f'({w[8] / (w[2] + w[3]) / CPU_HZ * 1e6:.2f} us at 25 MHz) from one IPI to the next')
    print(f'  own loops meanwhile: core 0 {w[9]}, core 1 {w[10]}')
    return w[1] == 1


DBL_ERRORS = {1: 'PASS', 3: '60 s with no ring and no stop', 5: 'spurious entries or a ring left pending',
              6: 'the own loop never ran'}


def dbell(n, path):
    mb_set(MB_APP, 0)                           # clear the last run's "DBL1" first
    mb_set(MB_APP + 12, 0)                      # the stop word
    load(path)
    t = time.time()
    while mb(MB_APP) != 0x44424C30:             # "DBL0": handler installed
        if time.time() - t > 10:
            sys.exit(f'dbell: the program did not start (word 16 {mb(MB_APP):08x})')
        time.sleep(0.01)
    lat, lost = [], 0
    for i in range(1, n + 1):
        v = 0xDB00_0000 | i
        t0 = time.perf_counter()
        mb_set(MB_DOORBELL, v)
        while mb(MB_APP + 2) != v:              # the handler's echo
            if time.perf_counter() - t0 > 1.0:
                lost += 1
                break
        lat.append(time.perf_counter() - t0)
    mb_set(MB_APP + 12, 1)                      # stop
    t = time.time()
    while mb(MB_APP) != 0x44424C31:             # "DBL1"
        if time.time() - t > 10:
            sys.exit(f'dbell: no result in 10 s (word 16 {mb(MB_APP):08x})')
        time.sleep(0.01)
    w = [mb(MB_APP + i) for i in range(7)]
    mb_set(MB_APP + 12, 0)                      # the stop word back to 0 (ipi reads word 28 as N)
    ok = w[1] == 1 and w[3] == n and lost == 0
    print(f"dbell: {'PASS' if ok else 'FAIL'} (firmware: {DBL_ERRORS.get(w[1], f'error {w[1]}')})")
    print(f'  rings {n}, taken {w[3]}, unanswered within 1 s {lost}; spurious entries {w[4]}, '
          f'left pending {w[6]}')
    lat.sort()
    print(f'  host write to echo seen: median {lat[len(lat) // 2] * 1e6:.1f} us, '
          f'min {lat[0] * 1e6:.1f}, max {lat[-1] * 1e6:.1f} (includes the host polling BAR0)')
    print(f'  own loop meanwhile: {w[5]}')
    return ok


def main():
    c = sys.argv[1] if len(sys.argv) > 1 else 'status'
    if c == 'status':
        status()
    elif c == 'reset':
        wr(m, CPU_CTL, 0)
        time.sleep(0.01)
        wr(m, CPU_CTL, 1)
        time.sleep(0.2)
        status()
    elif c == 'hold':
        wr(m, CPU_CTL, 0)
    elif c == 'run':
        wr(m, CPU_CTL, 1)
    elif c == 'test':
        command(CMD_TEST, int(sys.argv[2], 0), int(sys.argv[3], 0), timeout=120)
        status()
    elif c == 'load':
        load(sys.argv[2], int(sys.argv[3], 0) if len(sys.argv) > 3 else 0x0100_0000)
        time.sleep(0.5)
        status()
    elif c == 'core-run':
        command(CMD_CORE_RUN, int(sys.argv[2], 0))
        time.sleep(0.1)
        status()
    elif c == 'smp':
        here = os.path.dirname(os.path.abspath(__file__))
        ok = smp(sys.argv[2] if len(sys.argv) > 2 else os.path.join(here, '../fw/out/smp.bin'))
        sys.exit(0 if ok else 1)
    elif c == 'ipi':
        here = os.path.dirname(os.path.abspath(__file__))
        ok = ipi(sys.argv[2] if len(sys.argv) > 2 else os.path.join(here, '../fw/out/ipi.bin'))
        sys.exit(0 if ok else 1)
    elif c == 'dbell':
        here = os.path.dirname(os.path.abspath(__file__))
        ok = dbell(int(sys.argv[2], 0) if len(sys.argv) > 2 else 1000,
                   sys.argv[3] if len(sys.argv) > 3 else os.path.join(here, '../fw/out/dbell.bin'))
        sys.exit(0 if ok else 1)
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main()
